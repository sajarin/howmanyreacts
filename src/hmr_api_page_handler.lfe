(defmodule hmr_api_page_handler
  "Handler for /is/[...] routes with server-side data preloading"
  (export (init 2)))

(defun init (req state)
  (let* ((path-info (cowboy_req:path_info req))
         (package (if (orelse (=:= path-info 'undefined) (=:= path-info '()))
                     'undefined
                     (list_to_binary (string:join (lists:map #'binary_to_list/1 path-info) "/"))))
         (priv-dir (code:priv_dir 'hmr_api))
         (index-file (filename:join `(,priv-dir "static" "index.html"))))
    (case (file:read_file index-file)
      (`#(ok ,html)
       (let ((final-html (maybe-inject-preload html package)))
         (cowboy_req:reply 200
                          `#m(#"content-type" #"text/html; charset=utf-8"
                              #"cache-control" #"public, max-age=60")
                          final-html
                          req)
         `#(ok ,req ,state)))
      (`#(error ,_)
       (cowboy_req:reply 500
                        `#m(#"content-type" #"text/plain")
                        #"Internal Server Error"
                        req)
       `#(ok ,req ,state)))))

(defun maybe-inject-preload (html package)
  "Inject preloaded data if package is cached"
  (case package
    ('undefined html)
    (_
     (case (get-cached-data package)
       (`#(ok ,data)
        (inject-preload html package data))
       (`#(error ,_)
        html)))))

(defun get-cached-data (package)
  "Get package data from cache"
  (let ((latest-key (binary-concat package #":latest")))
    (case (hmr_api_cache:get latest-key)
      (`#(ok ,version)
       (let ((versioned-key (binary-concat package #"@" version)))
         (hmr_api_cache:get versioned-key)))
      (error error))))

(defun inject-preload (html package data)
  "Inject preloaded data into HTML before </head>"
  (let* ((preload-json (jsx:encode `#m(#"name" ,package #"data" ,data)))
         (script (erlang:iolist_to_binary
                  `(#"<script>window.__PRELOAD__=" ,preload-json #"</script></head>"))))
    (binary:replace html #"</head>" script)))

(defun binary-concat (a b)
  (erlang:iolist_to_binary `(,a ,b)))

(defun binary-concat (a b c)
  (erlang:iolist_to_binary `(,a ,b ,c)))
