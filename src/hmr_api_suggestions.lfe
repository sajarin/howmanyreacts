(defmodule hmr_api_suggestions
  "Serves precomputed search suggestions"
  (export (init 2)
          (load_suggestions 1)
          (lookup 1)))

;; ETS table for suggestions
(defun table () 'hmr_api_suggestions)

(defun init (req state)
  (let* ((path-info (cowboy_req:path_info req))
         (query (if (=:= path-info '())
                   #""
                   (list_to_binary (string:join (lists:map #'binary_to_list/1 path-info) "/")))))
    (case (lookup query)
      (`#(ok ,suggestions)
       (cowboy_req:reply 200
                        `#m(#"content-type" #"application/json"
                            #"access-control-allow-origin" #"*"
                            #"cache-control" #"public, max-age=3600")
                        (jsx:encode suggestions)
                        req))
      (`#(error ,_)
       (cowboy_req:reply 200
                        `#m(#"content-type" #"application/json"
                            #"access-control-allow-origin" #"*")
                        #"[]"
                        req)))
    `#(ok ,req ,state)))

(defun load_suggestions (file-path)
  "Load suggestions.json into ETS table"
  (case (file:read_file file-path)
    (`#(ok ,content)
     (let* ((json (jsx:decode content '(return_maps)))
            (table (ensure-table)))
       (maps:foreach
        (lambda (key val)
          (let ((key-lower (string:lowercase (binary_to_list key))))
            (ets:insert table `#(,(list_to_binary key-lower) ,val))))
        json)
       (io:format "Loaded ~p suggestion prefixes from ~s~n"
                  `(,(maps:size json) ,file-path))
       `#(ok ,(maps:size json))))
    (`#(error ,reason)
     `#(error ,reason))))

(defun ensure-table ()
  "Create ETS table if it doesn't exist"
  (case (ets:whereis (table))
    ('undefined
     (ets:new (table) '(named_table public set)))
    (tid tid)))

(defun lookup (query)
  "Get suggestions for a query prefix"
  (let* ((key (string:lowercase (binary_to_list query)))
         (key-bin (list_to_binary key)))
    (case (catch (ets:lookup (table) key-bin))
      (`(#(,_key ,suggestions))
       `#(ok ,suggestions))
      (_ `#(error not_found)))))
