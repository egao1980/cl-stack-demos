(defpackage #:http-fetch-app
  (:use #:cl)
  (:local-nicknames (#:worker #:cl-stack-web-worker)
                    (#:bridge #:js-bridge-protocol)
                    (#:hp #:http-protocol)
                    (#:config #:cl-stack-config))
  (:export #:start #:entry #:map-octet))
(in-package #:http-fetch-app)

;;; The application: what is in the .wasm. The page calls the operations; the requests are
;;; http-protocol's, as on any other target.

(defun url (server path)
  "PATH on SERVER, a key of the configuration: \"api\", the page's origin, or \"other\"."
  (concatenate 'string
               (config:get-string config:*config* (concatenate 'string server ".url"))
               path))

(defun text (octets)
  (encoding-protocol:decode octets :encoding :utf-8))

(defun condition-text (condition)
  (format nil "~a: ~a" (type-of condition) condition))

(defun show (text)
  "Show a line of the stream on the page."
  (bridge:js-call "page.show" text))

;;; A blocking request.
(bridge:define-operation "forecast" (args)
  (declare (ignore args))
  (let* ((response (http:get (url "api" "/api/forecast.json") :timeout 5 :raise-for-status t))
         (forecast (json-protocol:decode (text (hp:response-body response))))
         (tomorrow (aref (gethash "days" forecast) 1)))
    (format nil "~a tomorrow: ~a °C, ~a"
            (gethash "city" forecast) (gethash "high" tomorrow) (gethash "sky" tomorrow))))

;;; A binary body: octets, with no text in between.
(defun map-octet (index)
  "The octet that the server puts at INDEX."
  (logand 255 (logxor index (ash index -8) (ash index -16))))

(bridge:define-operation "download" (args)
  (declare (ignore args))
  (let* ((began (get-internal-real-time))
         (octets (hp:response-body
                  (http:get (url "api" "/api/map.bin") :timeout 30 :raise-for-status t)))
         (ms (round (* 1000 (- (get-internal-real-time) began)) internal-time-units-per-second)))
    (format nil "~a octets in ~d ms, ~:[damaged~;as the server sent them~]"
            (length octets) ms
            ;; a sample: a prime step, so that every column of the pattern is seen
            (loop for index from 0 below (length octets) by 251
                  always (= (aref octets index) (map-octet index))))))

;;; A streamed response: the operation returns at once, the chunks are later messages.
(defvar *stream-request* nil "The handle of the last streamed request.")

(defun follow (body)
  "Show each part of BODY when it comes."
  (let ((buffer (make-array 4096 :element-type '(unsigned-byte 8))))
    (setf (hp:body-pipe-on-data body)
          (lambda ()
            (handler-case
                (loop while (listen body)
                      for end = (hp:stream-read-available body buffer)
                      do (when (zerop end)
                           (show "end of the response")
                           (return))
                         (show (string-right-trim '(#\Newline) (text (subseq buffer 0 end)))))
              (hp:http-error (condition) (show (condition-text condition))))))))

(bridge:define-operation "departures" (args)
  (declare (ignore args))
  (setf *stream-request*
        (hp:send-async hp:*http-backend* (hp:make-http-client hp:*http-backend*)
                       (hp:make-http-request :method :get :url (url "api" "/api/departures")
                                             :want-stream t)
                       :callback (lambda (response)
                                   (show (format nil "status ~d" (hp:response-status response)))
                                   (follow (hp:response-body response)))
                       :error-callback (lambda (condition) (show (condition-text condition)))))
  "asked")

(bridge:define-operation "stop" (args)
  (declare (ignore args))
  (when *stream-request*
    (hp:cancel-request hp:*http-backend* *stream-request*))
  "canceled")

;;; Requests that fail: a server that does not allow this page, and a header that the
;;; browser does not let a script set.
(bridge:define-operation "other-server" (args)
  (declare (ignore args))
  (handler-case (text (hp:response-body (http:get (url "other" "/api/forecast.json") :timeout 5)))
    (hp:http-error (condition) (condition-text condition))))

(bridge:define-operation "own-host" (args)
  (declare (ignore args))
  (handler-case (text (hp:response-body (http:get (url "api" "/api/forecast.json")
                                                  :headers '(("Host" . "elsewhere.example")))))
    (hp:http-error (condition) (condition-text condition))))

(defun start (config-file)
  "Once, when the world starts. JavaScript calls functions of one string that return one."
  (worker:start-app config-file)
  "started")

(defun entry (text)
  "What JavaScript calls for each message."
  (worker:serve-message text))
