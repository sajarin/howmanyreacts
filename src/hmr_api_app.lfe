(defmodule hmr_api_app
  (behaviour application)
  (export (start 2) (stop 1)))

(defun start (_type _args)
  (let* ((port (application:get_env 'hmr_api 'port 8080))
         (priv-dir (code:priv_dir 'hmr_api))
         (static-dir (filename:join priv-dir "static"))
         (index-file (filename:join static-dir "index.html"))
         (dispatch (cowboy_router:compile
                    (list (tuple '_ (list (tuple #"/api/analyze/:package" 'hmr_api_handler '())
                                          (tuple #"/api" 'hmr_api_handler '())
                                          (tuple #"/health" 'hmr_api_health_handler '())
                                          (tuple #"/is/[...]" 'cowboy_static (tuple 'file index-file))
                                          (tuple #"/" 'cowboy_static (tuple 'file index-file))
                                          (tuple #"/[...]" 'cowboy_static (tuple 'dir static-dir))))))))
    (cowboy:start_clear 'http_listener
                        `#m(socket_opts (#(port ,port)))
                        `#m(env #m(dispatch ,dispatch)))
    (io:format "hmr-api started on port ~p~n" `(,port))
    (let ((result (hmr_api_sup:start_link)))
      ;; Load precomputed cache after supervisor starts
      (load-precomputed-cache priv-dir)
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

(defun stop (_state)
  'ok)
