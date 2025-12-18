(defmodule hmr_api_health_handler
  (export (init 2)))

(defun init (req state)
  (let ((response `#m(#"status" #"ok" #"service" #"hmr-api")))
    (cowboy_req:reply 200
                      `#m(#"content-type" #"application/json")
                      (jsx:encode response)
                      req)
    `#(ok ,req ,state)))
