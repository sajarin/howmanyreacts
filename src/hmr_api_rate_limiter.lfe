(defmodule hmr_api_rate_limiter
  (behaviour gen_server)
  (export (start_link 0) (check 1) (check 2))
  (export (init 1) (handle_call 3) (handle_cast 2)
          (handle_info 2) (terminate 2) (code_change 3)))

;; Configuration
(defun max-requests () 60)      ; requests per window
(defun window-seconds () 60)    ; 1 minute window
(defun cleanup-interval () 60000) ; cleanup every 60s

(defun start_link ()
  (gen_server:start_link `#(local hmr_rate_limiter) 'hmr_api_rate_limiter '() '()))

(defun check (ip)
  "Check if IP is within rate limit. Returns ok | #(error, retry_after_seconds)"
  (check ip (max-requests)))

(defun check (ip max-req)
  (gen_server:call 'hmr_rate_limiter `#(check ,ip ,max-req)))

;; gen_server callbacks
(defun init (_args)
  (let ((table (ets:new 'rate_limits '(set protected))))
    (erlang:send_after (cleanup-interval) (self) 'cleanup)
    `#(ok ,table)))

(defun handle_call
  ((`#(check ,ip ,max-req) _from table)
   (let ((result (check-rate-limit table ip max-req)))
     `#(reply ,result ,table)))
  ((_ _from table)
   `#(reply #(error unknown) ,table)))

;; Check rate limit logic
(defun check-rate-limit (table ip max-req)
  (let* ((now (erlang:system_time 'second))
         (window-start (- now (window-seconds))))
    (case (ets:lookup table ip)
      ('()
       ;; No record, create one
       (ets:insert table `#(,ip (,now)))
       'ok)
      (`(#(,_key ,timestamps))
       ;; Filter to only timestamps in current window
       (let ((valid (filter-valid timestamps window-start)))
         (if (>= (length valid) max-req)
           ;; Rate limited
           (let* ((oldest (lists:min valid))
                  (retry-after (+ 1 (- (+ oldest (window-seconds)) now))))
             `#(error ,retry-after))
           ;; Allow request
           (progn
             (ets:insert table `#(,ip ,(cons now valid)))
             'ok)))))))

(defun filter-valid (timestamps window-start)
  (lists:filter (lambda (ts) (> ts window-start)) timestamps))

(defun handle_cast (_ table)
  `#(noreply ,table))

(defun handle_info
  (('cleanup table)
   (cleanup-old-entries table)
   (erlang:send_after (cleanup-interval) (self) 'cleanup)
   `#(noreply ,table))
  ((_ table)
   `#(noreply ,table)))

(defun cleanup-old-entries (table)
  (let ((window-start (- (erlang:system_time 'second) (window-seconds))))
    (lists:foreach
     (lambda (entry)
       (let ((`#(,key ,timestamps) entry))
         (let ((valid (filter-valid timestamps window-start)))
           (if (=:= valid '())
             (ets:delete table key)
             (ets:insert table `#(,key ,valid))))))
     (ets:tab2list table))))

(defun terminate (_reason _table)
  'ok)

(defun code_change (_old-vsn table _extra)
  `#(ok ,table))
