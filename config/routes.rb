Rails.application.routes.draw do
  post '/api/start', to: 'fsm#start'
  post '/api/event', to: 'fsm#event'
  post '/api/schema/reload', to: 'fsm#reload_schema'
  get  '/api/session/:id', to: 'fsm#show_session'

  post '/api/admin/schema', to: 'fsm#admin_load_schema'
  get  '/api/admin/stats',  to: 'fsm#admin_stats'
  get  '/api/schema', to: 'fsm#show_schema'
  get  '/api/session/:id/schema', to: 'fsm#show_session_schema'
end
