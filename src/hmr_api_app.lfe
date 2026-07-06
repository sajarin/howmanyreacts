(defmodule hmr_api_app
  (behaviour application)
  (export (start 2) (stop 1)))

(defun start (_type _args)
  (let* ((port (application:get_env 'hmr_api 'port 8080))
         (priv-dir (code:priv_dir 'hmr_api))
         (static-dir (filename:join priv-dir "static"))
         (index-file (filename:join static-dir "index.html"))
         (dispatch (cowboy_router:compile
                    (list (tuple '_ (list (tuple #"/api/analyze/[...]" 'hmr_api_handler '())
                                          (tuple #"/api/suggest/[...]" 'hmr_api_suggestions '())
                                          (tuple #"/api" 'hmr_api_handler '())
                                          (tuple #"/health" 'hmr_api_health_handler '())
                                          (tuple #"/is/[...]" 'hmr_api_page_handler '())
                                          (tuple #"/" 'hmr_api_page_handler '())
                                          (tuple #"/[...]" 'cowboy_static (tuple 'dir static-dir))))))))
    ;; Start supervisor (which starts hmr_cache) and load data BEFORE
    ;; accepting HTTP requests. Otherwise a cold-start request can race the
    ;; boot and hit the page handler while hmr_cache is not yet registered,
    ;; producing {noproc, ...} crashes and 500s.
    (let ((result (hmr_api_sup:start_link)))
      (load-precomputed-cache priv-dir)
      (load-suggestions priv-dir)
      (cowboy:start_clear 'http_listener
                          `#m(socket_opts (#(port ,port)))
                          `#m(env #m(dispatch ,dispatch)))
      (io:format "hmr-api started on port ~p~n" `(,port))
      result)))

(defun load-precomputed-cache (priv-dir)
  "Load precomputed.json into cache if it exists"
  (let ((cache-file (filename:join priv-dir "precomputed.json")))
    (case (filelib:is_file cache-file)
      ('true
       (case (hmr_api_cache:load_precomputed cache-file)
         (`#(ok ,count)
          (io:format "Loaded ~p packages into cache~n" `(,count)))
         (`#(error ,reason)
          (io:format "Failed to load cache: ~p~n" `(,reason)))))
      ('false
       (io:format "No precomputed.json found at ~s~n" `(,cache-file))))))

(defun load-suggestions (priv-dir)
  "Load suggestions.json if it exists"
  (let ((suggestions-file (filename:join priv-dir "suggestions.json")))
    (case (filelib:is_file suggestions-file)
      ('true
       (hmr_api_suggestions:load_suggestions suggestions-file))
      ('false
       (io:format "No suggestions.json found at ~s~n" `(,suggestions-file))))))

(defun stop (_state)
  'ok)
