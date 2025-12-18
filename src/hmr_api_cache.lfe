(defmodule hmr_api_cache
  (behaviour gen_server)
  (export (start_link 0)
          (get 1) (store 2) (store_permanent 2) (load_precomputed 1) (stats 0))
  (export (init 1) (handle_call 3) (handle_cast 2)
          (handle_info 2) (terminate 2) (code_change 3)))

(defrecord state
  table)

(defun start_link ()
  (gen_server:start_link `#(local hmr_cache) 'hmr_api_cache '() '()))

(defun get (key)
  (gen_server:call 'hmr_cache `#(get ,key)))

(defun store (key value)
  "Cache with version in key - never expires"
  (gen_server:cast 'hmr_cache `#(put ,key ,value)))

(defun store_permanent (key value)
  "Alias for store - all entries are permanent now"
  (store key value))

(defun load_precomputed (file-path)
  "Load precomputed JSON file into cache"
  (gen_server:call 'hmr_cache `#(load ,file-path) 30000))

(defun stats ()
  "Get cache statistics"
  (gen_server:call 'hmr_cache 'stats))

;; gen_server callbacks
(defun init (_args)
  (let ((table (ets:new 'hmr_cache '(set protected named_table))))
    `#(ok ,(make-state table table))))

(defun handle_call
  ((`#(get ,key) _from (= (match-state table table) state))
   (case (ets:lookup table key)
     ('()
      `#(reply #(error not_found) ,state))
     (`(#(,_key ,value))
      `#(reply #(ok ,value) ,state))))
  ((`#(load ,file-path) _from (= (match-state table table) state))
   (case (file:read_file file-path)
     (`#(ok ,binary)
      (let* ((json (jsx:decode binary '(return_maps)))
             (count (load-json-to-ets table json)))
        (io:format "Loaded ~p packages from ~s~n" `(,count ,file-path))
        `#(reply #(ok ,count) ,state)))
     (`#(error ,reason)
      `#(reply #(error ,reason) ,state))))
  (('stats _from (= (match-state table table) state))
   (let ((size (ets:info table 'size)))
     `#(reply #m(size ,size) ,state)))
  ((_ _from state)
   `#(reply #(error unknown) ,state)))

(defun handle_cast
  ((`#(put ,key ,value) (= (match-state table table) state))
   (ets:insert table `#(,key ,value))
   `#(noreply ,state))
  ((_ state)
   `#(noreply ,state)))

(defun handle_info (_msg state)
  `#(noreply ,state))

(defun terminate (_reason _state)
  'ok)

(defun code_change (_old-vsn state _extra)
  `#(ok ,state))

;; Internal helpers
(defun load-json-to-ets (table json)
  "Load JSON map into ETS, keyed by package@version and package:latest"
  (let ((entries (maps:to_list json)))
    (lists:foreach
     (lambda (entry)
       (let* ((`#(,pkg-bin ,data) entry)
              (pkg (if (is_binary pkg-bin) (binary_to_list pkg-bin) pkg-bin))
              (version (maps:get #"version" data #"unknown"))
              (version-str (if (is_binary version) (binary_to_list version) version))
              (versioned-key (list_to_binary (++ pkg "@" version-str)))
              (latest-key (list_to_binary (++ pkg ":latest"))))
         ;; Store versioned data
         (ets:insert table `#(,versioned-key ,data))
         ;; Store latest pointer
         (ets:insert table `#(,latest-key ,version))))
     entries)
    (length entries)))
