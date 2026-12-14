class FsmController < ApplicationController

  SCHEMA_PATH = Rails.root.join('schema.txt')
  ADMIN_TOKEN = 'Admin'

  # ---------- Парсинг схемы ----------
  def self.parse_schema(text)
    schema = {}
    text.each_line do |line|
      line = line.strip
      next if line.empty? || line.start_with?('#')
      from, event, to = line.split(':').map(&:strip)
      next unless from && event && to
      schema[from] ||= {}
      schema[from][event] = to
    end
    schema
  end

  def self.load_schema_from_file
    parse_schema(File.read(SCHEMA_PATH))
  end

  # Эталонная схема (общая для новых подключений)
  @@current_schema = load_schema_from_file
  @@sessions = {}

  def self.current_schema
    @@current_schema
  end

  def self.sessions
    @@sessions
  end

  # Глубокий клон — паттерн Прототип
  def self.deep_dup(obj)
    Marshal.load(Marshal.dump(obj))
  end

  # ---------- API ----------

  # POST /api/start
  def start
    name = params[:name] || 'unknown'
    session_id = SecureRandom.uuid
    # Паттерн Прототип: каждый клиент получает свой клон эталонной схемы
    session_schema = self.class.deep_dup(@@current_schema)
    @@sessions[session_id] = {
      name: name,
      currentState: '1',
      schema: session_schema
    }
    Rails.logger.info "START session=#{session_id} name=#{name} state=1 topic=start"
    render json: {
      sessionId: session_id,
      state: '1',
      events: events_for(session_schema, '1')
    }
  end

  # POST /api/event
  def event
    session_id = params[:sessionId]
    event_name = params[:event]
    sess = @@sessions[session_id]
    return render json: { ok: false, error: 'Сессия не найдена' }, status: :not_found unless sess

    current = sess[:currentState]
    next_state = sess[:schema].dig(current, event_name)

    unless next_state
      Rails.logger.info "INVALID session=#{session_id} state=#{current} event=#{event_name} topic=event"
      return render json: {
        ok: false,
        error: "Событие #{event_name} недопустимо в состоянии #{current}",
        state: current,
        events: events_for(sess[:schema], current)
      }
    end

    Rails.logger.info "WORK session=#{session_id} state=#{next_state} event=#{event_name} topic=event"
    sess[:currentState] = next_state
    render json: {
      ok: true,
      state: next_state,
      events: events_for(sess[:schema], next_state)
    }
  end

  # POST /api/schema/reload
  # Перечитывает schema.txt в ЭТАЛОН. Старые сессии не трогает.
  def reload_schema
    @@current_schema = self.class.load_schema_from_file
    render json: { ok: true }
  end

  # GET /api/session/:id
  def show_session
    sess = @@sessions[params[:id]]
    return render json: { error: 'not found' }, status: :not_found unless sess
    render json: {
      state: sess[:currentState],
      events: events_for(sess[:schema], sess[:currentState])
    }
  end

  # GET /api/schema
  # Эталонная схема (для новых сессий)
  def show_schema
    render json: { ok: true, schema: @@current_schema }
  end

  # GET /api/session/:id/schema
  # Схема конкретной сессии (с учётом версии, зафиксированной при /start)
  def show_session_schema
    sess = @@sessions[params[:id]]
    return render json: { ok: false, error: 'not found' }, status: :not_found unless sess
    render json: { ok: true, state: sess[:currentState], schema: sess[:schema] }
  end

  # ---------- Админка ----------

  # POST /api/admin/schema
  # Тело: { admin_token: "...", schema: "1:login:2\n2:logout:1\n..." }
  def admin_load_schema
    unless params[:admin_token] == ADMIN_TOKEN
      return render json: { ok: false, error: 'Forbidden' }, status: :forbidden
    end

    raw = params[:schema].to_s
    if raw.strip.empty?
      return render json: { ok: false, error: 'Пустая схема' }, status: :bad_request
    end

    new_schema = self.class.parse_schema(raw)
    if new_schema.empty?
      return render json: { ok: false, error: 'Схема не распарсилась' }, status: :bad_request
    end

    @@current_schema = new_schema
    Rails.logger.info "ADMIN schema reloaded, states=#{new_schema.keys.join(',')}"
    render json: { ok: true, states: new_schema.keys, message: 'New schema active for new sessions' }
  end

  # GET /api/admin/stats
  def admin_stats
    unless params[:admin_token] == ADMIN_TOKEN
      return render json: { ok: false, error: 'Forbidden' }, status: :forbidden
    end

    list = @@sessions.map do |id, sess|
      {
        sessionId: id,
        name: sess[:name],
        state: sess[:currentState],
        schema_hash: sess[:schema].hash,
        schema_states: sess[:schema].keys
      }
    end

    render json: {
      ok: true,
      current_schema_states: @@current_schema.keys,
      sessions_count: list.size,
      sessions: list
    }
  end

  private

  def events_for(schema, state)
    (schema[state] || {}).map do |event, target|
      { event: event, target: target }
    end
  end
end
