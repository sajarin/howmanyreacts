(defmodule hmr_api_handler
  (export (init 2)))

(defun init (req state)
  (let ((method (cowboy_req:method req))
        (path (cowboy_req:path req)))
    (case `#(,method ,path)
      (`#(#"GET" #"/api")
       (reply-json req 200 `#m(#"name" #"hmr-api"
                               #"version" #"0.1.0"
                               #"endpoints" (#"/api/analyze/:package"))))
      (`#(#"GET" ,_)
       (handle-with-rate-limit req))
      (_
       (reply-json req 405 `#m(#"error" #"Method not allowed"))))
    `#(ok ,req ,state)))

;; Get client IP from request (handles X-Forwarded-For for proxies)
(defun get-client-ip (req)
  (case (cowboy_req:header #"x-forwarded-for" req)
    ('undefined
     (let ((`#(,ip ,_port) (cowboy_req:peer req)))
       (inet:ntoa ip)))
    (forwarded
     ;; Take first IP from X-Forwarded-For
     (binary_to_list (hd (binary:split forwarded #","))))))

;; Rate limit wrapper
(defun handle-with-rate-limit (req)
  (let ((ip (get-client-ip req)))
    (case (hmr_api_rate_limiter:check ip)
      ('ok
       (handle-analyze req))
      (`#(error ,retry-after)
       (reply-json req 429 `#m(#"error" #"Rate limit exceeded"
                               #"retry_after" ,retry-after))))))

;; Packages known to cause OOM or timeout issues (very large bundles)
;; Also includes packages with non-JS imports (SVG, CSS modules) that can't be analyzed
(defun blocked-packages ()
  '(#"@cloudscape-design/components"
    #"@aws-amplify/ui-react"
    #"@mui/material"
    #"@chakra-ui/react"
    #"antd"
    #"@ant-design/icons"
    #"aws-sdk"
    #"firebase"
    #"@google-cloud/storage"
    #"three"
    #"@tensorflow/tfjs"
    #"pdf-lib"
    #"pdfjs-dist"
    #"monaco-editor"
    #"@angular/core"
    #"@angular/material"
    ;; Backstage packages have SVG imports that can't be bundled
    #"@backstage/core-components"
    #"@backstage/core-plugin-api"
    #"@backstage/plugin-catalog"
    #"@incident-io/backstage"))

;; Validate package name (defense in depth - also validated in camelcost)
(defun validate-package-name (package)
  (let ((pkg-str (binary_to_list package)))
    (cond
      ;; Max length 214 (npm limit)
      ((> (length pkg-str) 214)
       #(error #"Package name too long"))
      ;; Block dangerous characters (shell injection, path traversal)
      ((=/= 'nomatch (re:run package "[;&|`$(){}\\[\\]<>\\\\!#*?\"'\\n\\r\\t]|\\.\\./"))
       #(error #"Invalid characters in package name"))
      ;; Must look like a valid npm package
      ((=:= 'nomatch (re:run package "^(@[a-z0-9\\-~][a-z0-9\\-._~]*/)?[a-z0-9\\-~][a-z0-9\\-._~]*(@[a-z0-9.\\-]+)?$" '(caseless)))
       #(error #"Invalid package name format"))
      ('true
       'ok))))

(defun is-blocked-package (package)
  "Check if package is known to cause OOM/timeout"
  (lists:member package (blocked-packages)))

(defun handle-analyze (req)
  (let ((path-info (cowboy_req:path_info req)))
    ;; path_info is a list of path segments after /api/analyze/
    ;; e.g., ["@agentic", "hacker-news"] or ["lodash"]
    (if (=:= path-info '())
      (reply-json req 400 `#m(#"error" #"Missing package name"))
      (let ((package (list_to_binary (string:join (lists:map #'binary_to_list/1 path-info) "/"))))
        ;; Validate package name first
        (case (validate-package-name package)
          (`#(error ,reason)
           (reply-json req 400 `#m(#"error" ,reason)))
          ('ok
           ;; Check if we have a cached latest version
           (let ((latest-key (binary-concat package #":latest")))
             (case (hmr_api_cache:get latest-key)
               (`#(ok ,version)
                ;; We know the latest version, check versioned cache
                (let ((versioned-key (binary-concat package #"@" version)))
                  (case (hmr_api_cache:get versioned-key)
                    (`#(ok ,cached)
                     (reply-json req 200 cached))
                    (`#(error ,_)
                     ;; Version cache miss (shouldn't happen), re-analyze
                     (analyze-and-cache req package)))))
               (`#(error ,_)
                ;; Don't know latest version, analyze
                (analyze-and-cache req package))))))))))

(defun analyze-and-cache (req package)
  ;; Check if this package is blocked (too large for real-time analysis)
  (case (is-blocked-package package)
    ('true
     (reply-json req 400 `#m(#"error" #"Package too large to analyze in real-time. Try a smaller package or check back later."
                             #"package" ,package)))
    ('false
     (io:format "Analyzing ~s~n" `(,package))
     (case (hmr_api_camelcost:analyze (binary_to_list package))
       (`#(ok ,data)
        ;; Get version from result
        (let* ((version (maps:get #"version" data #"unknown"))
               (versioned-key (binary-concat package #"@" version))
               (latest-key (binary-concat package #":latest")))
          ;; Cache with version key (permanent)
          (hmr_api_cache:store versioned-key data)
          ;; Update latest pointer
          (hmr_api_cache:store latest-key version)
          (reply-json req 200 data)))
       (`#(error ,error)
        (reply-json req 500 `#m(#"error" ,(list_to_binary error)
                                #"package" ,package)))))))

(defun binary-concat (a b)
  (erlang:iolist_to_binary `(,a ,b)))

(defun binary-concat (a b c)
  (erlang:iolist_to_binary `(,a ,b ,c)))

(defun reply-json (req status body)
  (cowboy_req:reply status
                    `#m(#"content-type" #"application/json"
                        #"access-control-allow-origin" #"*")
                    (jsx:encode body)
                    req))
