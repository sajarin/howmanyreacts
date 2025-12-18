(defmodule hmr_api_sup
  (behaviour supervisor)
  (export (start_link 0) (init 1)))

(defun start_link ()
  (supervisor:start_link `#(local hmr_api_sup) 'hmr_api_sup '()))

(defun init (_args)
  (let ((children `(#(camelcost_pool
                      #(hmr_api_camelcost start_link ())
                      permanent
                      5000
                      worker
                      (hmr_api_camelcost))
                    #(cache
                      #(hmr_api_cache start_link ())
                      permanent
                      5000
                      worker
                      (hmr_api_cache))
                    #(rate_limiter
                      #(hmr_api_rate_limiter start_link ())
                      permanent
                      5000
                      worker
                      (hmr_api_rate_limiter)))))
    `#(ok #(#(one_for_one 5 10) ,children))))
