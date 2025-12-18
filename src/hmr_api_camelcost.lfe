(defmodule hmr_api_camelcost
  (behaviour gen_server)
  (export (start_link 0)
          (analyze 1) (analyze 2))
  (export (init 1) (handle_call 3) (handle_cast 2)
          (handle_info 2) (terminate 2) (code_change 3)))

(defrecord state
  port
  pending
  mode)  ; 'port or 'docker

;; Public API
(defun start_link ()
  (gen_server:start_link `#(local camelcost) 'hmr_api_camelcost '() '()))

(defun analyze (package)
  (analyze package 120000))  ; 2 min timeout for docker

(defun analyze (package timeout)
  (gen_server:call 'camelcost `#(analyze ,package) timeout))

;; gen_server callbacks
(defun init (_args)
  (let ((mode (application:get_env 'hmr_api 'camelcost_mode 'port)))
    (case mode
      ('docker
       ;; Docker mode - no persistent port, spawn containers on demand
       `#(ok ,(make-state port 'undefined pending (maps:new) mode 'docker)))
      (_
       ;; Port mode - persistent connection to bun process
       (let* (((tuple 'ok path) (application:get_env 'hmr_api 'camelcost_path))
              (cmd (++ "bun " path))
              (port (erlang:open_port `#(spawn ,cmd)
                                      '(#(line 65536) exit_status use_stdio binary))))
         ;; Wait for ready signal
         (receive
           (`#(,port #(data #(eol ,_line))) 'ok))
         `#(ok ,(make-state port port pending (maps:new) mode 'port)))))))

(defun handle_call
  ((`#(analyze ,package) from (= (match-state mode 'docker) state))
   ;; Docker mode - spawn isolated container
   (let ((pkg-str (if (is_binary package) (binary_to_list package) package)))
     (spawn (lambda () (docker-analyze pkg-str from)))
     `#(noreply ,state)))
  ((`#(analyze ,package) from (= (match-state port port pending pending mode 'port) state))
   ;; Port mode - send to persistent process
   (let* ((id (erlang:unique_integer '(positive)))
          (pkg-bin (if (is_binary package) package (list_to_binary package)))
          (json (jsx:encode `#m(#"cmd" #"analyze" #"package" ,pkg-bin)))
          (msg (binary (json binary) (#"\n" binary))))
     (port_command port msg)
     `#(noreply ,(set-state-pending state (maps:put id from pending)))))
  ((_ _from state)
   `#(reply #(error unknown_command) ,state)))

;; Docker analysis - runs in isolated container
(defun docker-analyze (package from)
  "Run analysis in Docker container with security constraints"
  (let* ((cmd (io_lib:format
               "docker run --rm --network none --tmpfs /tmp:size=100m,mode=1777 --memory 512m --memory-swap 512m --cpus 1 --pids-limit 100 --user 1000:1000 --security-opt no-new-privileges camelcost:latest '~s' --json 2>/dev/null"
               `(,package)))
         (result (os:cmd (lists:flatten cmd))))
    (case (catch (jsx:decode (list_to_binary result) '(return_maps)))
      (`#(EXIT ,_)
       (gen_server:reply from `#(error "Docker analysis failed")))
      (data
       (case (maps:get #"error" data 'undefined)
         ('undefined
          (gen_server:reply from `#(ok ,data)))
         (err
          (gen_server:reply from `#(error ,(binary_to_list err)))))))))

(defun handle_cast (_msg state)
  `#(noreply ,state))

(defun handle_info
  ((`#(,port #(data #(eol ,line))) (= (match-state port port pending pending) state))
   (case (jsx:decode line '(return_maps))
     (`#m(#"ok" true #"data" ,data)
      ;; Reply to first waiting caller
      (let ((new-pending (reply-to-first pending `#(ok ,data))))
        `#(noreply ,(set-state-pending state new-pending))))
     (`#m(#"ok" false #"error" ,error)
      (let ((new-pending (reply-to-first pending `#(error ,(binary_to_list error)))))
        `#(noreply ,(set-state-pending state new-pending))))
     (_other
      ;; Ignore other messages (like ready)
      `#(noreply ,state))))
  ((`#(,_port #(exit_status ,status)) state)
   (io:format "camelcost port exited with status ~p, restarting~n" `(,status))
   `#(stop #(port_exit ,status) ,state))
  ((_msg state)
   `#(noreply ,state)))

(defun terminate (_reason state)
  (let ((port (state-port state)))
    (catch (erlang:port_close port))
    'ok))

(defun code_change (_old-vsn state _extra)
  `#(ok ,state))

;; Internal helpers
(defun reply-to-first (pending reply)
  "Reply to the first (oldest) pending request"
  (case (maps:to_list pending)
    ('() pending)
    ((cons (tuple id from) _rest)
     (gen_server:reply from reply)
     (maps:remove id pending))))
