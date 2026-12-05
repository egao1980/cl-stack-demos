;;;; A test oracle for the demo: the browser side of the CORS protocol, step by
;;;; step as the WHATWG Fetch Standard writes it (https://fetch.spec.whatwg.org/,
;;;; the living standard as read on 2026-12-05). It is not a library.
;;;;
;;;; A header list here is an alist of (name . value), in order, names compared
;;;; byte-case-insensitively. Credentials modes are :OMIT, :SAME-ORIGIN, :INCLUDE.
;;;; A cross-origin request (the demo's origins are not the server's) behaves the
;;;; same for :OMIT and :SAME-ORIGIN in the CORS check: only :INCLUDE counts.
;;;;
;;;; Each verdict function returns (values ok-p step reason): STEP names the
;;;; section and step that failed, REASON says why in plain words.

(in-package #:harness-demos-middleware)

(defparameter +fetch-url+ "https://fetch.spec.whatwg.org/")

;;; 2.2.2 Headers: get, extract header list values -------------------------------

(defun header-values (name headers)
  (loop for (n . v) in headers when (string-equal n name) collect v))

(defun header-get (name headers)
  "2.2.2 #concept-header-list-get: NIL (null) when NAME is absent, else every
value of NAME joined by 0x2C 0x20, in order."
  (let ((values (header-values name headers)))
    (and values (format nil "~{~a~^, ~}" values))))

(defun tchar-p (char)
  "RFC 9110 tchar: ALPHA / DIGIT / one of !#$%&'*+-.^_`|~"
  (or (char<= #\a char #\z) (char<= #\A char #\Z) (char<= #\0 char #\9)
      (find char "!#$%&'*+-.^_`|~")))

(defun token-p (string)
  (and (plusp (length string)) (every #'tchar-p string)))

(defun split-commas (value)
  "The elements of an RFC 9110 #rule list: split on commas, OWS trimmed, empty
elements dropped (the # rule allows them)."
  (loop for start = 0 then (1+ end)
        for end = (position #\, value :start start)
        for item = (string-trim '(#\Space #\Tab) (subseq value start end))
        unless (string= item "") collect item
        while end))

(defun extract-header-list-values (name headers &key single)
  "2.2.2 #extract-header-list-values, for the #method and #field-name lists
(3.3.4) and, with SINGLE, for Access-Control-Max-Age (delta-seconds).
NIL (null), :FAILURE, or the list of values (an integer for SINGLE)."
  (let ((values (header-values name headers)))
    (cond ((null values) nil)                             ; step 1
          ((and single (rest values)) :failure)           ; step 2
          (single                                         ; delta-seconds = 1*DIGIT
           (let ((v (first values)))
             (if (and (plusp (length v)) (every #'digit-char-p v))
                 (parse-integer v)
                 :failure)))
          (t                                              ; steps 3-5
           (let ((items (loop for v in values append (split-commas v))))
             (if (every #'token-p items) items :failure))))))

;;; 2.2.1 Methods --------------------------------------------------------------

(defun normalize-method (method)
  "2.2.1 #concept-method-normalize: DELETE GET HEAD OPTIONS POST PUT, in any
case, are uppercased. Any other method is sent as written (\"patch\" stays)."
  (if (member method '("DELETE" "GET" "HEAD" "OPTIONS" "POST" "PUT") :test #'string-equal)
      (string-upcase method)
      method))

(defun cors-safelisted-method-p (method)
  "2.2.1 #cors-safelisted-method: `GET`, `HEAD`, or `POST` (byte sequences)."
  (member method '("GET" "HEAD" "POST") :test #'string=))

;;; 2.2.2 Safelisted request-headers -----------------------------------------------

(defun cors-unsafe-request-header-byte-p (char)
  "2.2.2 #cors-unsafe-request-header-byte."
  (let ((code (char-code char)))
    (or (and (< code #x20) (/= code #x09))
        (member code '(#x22 #x28 #x29 #x3A #x3C #x3E #x3F #x40 #x5B #x5C #x5D #x7B #x7D #x7F)))))

(defun mime-essence (value)
  "The essence of a MIME type, or NIL. Reduced from mimesniff's parser to what
the demo sends: type \"/\" subtype, tokens, before any \";\"."
  (let* ((end (or (position #\; value) (length value)))
         (essence (string-trim '(#\Space #\Tab) (subseq value 0 end)))
         (slash (position #\/ essence)))
    (and slash
         (token-p (subseq essence 0 slash))
         (token-p (subseq essence (1+ slash)))
         (string-downcase essence))))

(defun cors-safelisted-request-header-p (name value)
  "2.2.2 #cors-safelisted-request-header."
  (cond ((> (length value) 128) nil)                      ; step 1
        ((string-equal name "accept")                     ; step 2
         (notany #'cors-unsafe-request-header-byte-p value))
        ((or (string-equal name "accept-language") (string-equal name "content-language"))
         (every (lambda (c) (or (char<= #\0 c #\9) (char<= #\A c #\Z) (char<= #\a c #\z)
                                (find c " *,-.;=")))
                value))
        ((string-equal name "content-type")
         (and (notany #'cors-unsafe-request-header-byte-p value)
              (member (mime-essence value)
                      '("application/x-www-form-urlencoded" "multipart/form-data" "text/plain")
                      :test #'equal)))
        ((string-equal name "range")
         ;; "bytes=" first-pos "-" [last-pos]; a null first-pos is not safelisted.
         (let ((dash (position #\- value)))
           (and (> (length value) 6) (string-equal "bytes=" value :end2 6) dash
                (> dash 6) (every #'digit-char-p (subseq value 6 dash))
                (every #'digit-char-p (subseq value (1+ dash))))))
        (t nil)))                                         ; "Otherwise: return false"

(defun cors-unsafe-request-header-names (headers)
  "2.2.2 #cors-unsafe-request-header-names: the unsafe names as a sorted,
lowercase set. Over 1024 bytes of safelisted values, those names count too."
  (let ((unsafe '()) (potentially '()) (size 0))
    (loop for (name . value) in headers
          do (if (cors-safelisted-request-header-p name value)       ; step 4
                 (progn (push name potentially) (incf size (length value)))
                 (push name unsafe)))
    (when (> size 1024) (setf unsafe (append potentially unsafe)))  ; step 5
    (sort (remove-duplicates (mapcar #'string-downcase unsafe) :test #'string=) ; step 6
          #'string<)))

(defun cors-non-wildcard-request-header-name-p (name)
  "2.2.2 #cors-non-wildcard-request-header-name: Authorization."
  (string-equal name "authorization"))

;;; 4.1 Main fetch, step 12: is there a preflight? ----------------------------------

(defun needs-preflight-p (method headers)
  "4.1 #main-fetch step 12, for fetch() (its unsafe-request flag is set): a
CORS-preflight when the method is not CORS-safelisted or there are CORS-unsafe
request-header names. (The use-CORS-preflight flag is not used here.)"
  (or (not (cors-safelisted-method-p method))
      (cors-unsafe-request-header-names headers)))

(defun preflight-request-headers (origin method headers)
  "4.8 #cors-preflight-fetch steps 1-5: the preflight's own header list. The
Origin header is the request's serialized origin (3.2)."
  (let ((unsafe (cors-unsafe-request-header-names headers)))
    (append (list (cons "Origin" origin)
                  (cons "Accept" "*/*")                                   ; step 2
                  (cons "Access-Control-Request-Method" method))          ; step 3
            (when unsafe                                                  ; steps 4-5
              ;; joined by "," with no space, "for better or worse"
              (list (cons "Access-Control-Request-Headers" (format nil "~{~a~^,~}" unsafe)))))))

;;; 4.10 CORS check -------------------------------------------------------------

(defun cors-check (origin credentials response-headers)
  "4.10 #cors-check. ORIGIN is the byte-serialized request origin (the Origin
header the browser sent)."
  (let ((allow (header-get "access-control-allow-origin" response-headers))) ; step 1
    (cond ((null allow)                                                       ; step 2
           (values nil "4.10 step 2" "no Access-Control-Allow-Origin"))
          ((and (not (eq credentials :include)) (string= allow "*"))          ; step 3
           (values t "4.10 step 3" "Access-Control-Allow-Origin is *"))
          ((string/= allow origin)                                            ; step 4
           (values nil "4.10 step 4"
                   (if (string= allow "*")
                       "* with credentials \"include\""
                       (format nil "Access-Control-Allow-Origin ~s is not the origin ~s"
                               allow origin))))
          ((not (eq credentials :include))                                    ; step 5
           (values t "4.10 step 5" "the origin matches"))
          ((equal (header-get "access-control-allow-credentials" response-headers)
                  "true")                                                     ; step 7
           (values t "4.10 step 7" "the origin matches, Allow-Credentials is true"))
          (t                                                                  ; step 8
           (values nil "4.10 step 8" "credentials \"include\" without Allow-Credentials: true")))))

;;; 4.8 CORS-preflight fetch, step 7 ------------------------------------------------

(defun ok-status-p (status)
  "2.2.3 #ok-status: 200 to 299, inclusive."
  (<= 200 status 299))

(defun cors-preflight-verdict (origin method headers credentials status response-headers)
  "4.8 #cors-preflight-fetch steps 7-8, for the request (METHOD, the author
HEADERS, CREDENTIALS) and the preflight's response (STATUS, RESPONSE-HEADERS)."
  ;; Step 7: "If a CORS check for request and response returns success and
  ;; response's status is an ok status". The check uses the request's own
  ;; credentials mode, not the preflight's.
  (multiple-value-bind (ok step reason) (cors-check origin credentials response-headers)
    (unless ok
      (return-from cors-preflight-verdict
        (values nil (format nil "4.8 step 8 (~a)" step) reason))))
  (unless (ok-status-p status)
    (return-from cors-preflight-verdict
      (values nil "4.8 step 8 (ok status)" (format nil "status ~d" status))))
  (let ((methods (extract-header-list-values "access-control-allow-methods" response-headers)) ; 7.1
        (names (extract-header-list-values "access-control-allow-headers" response-headers))   ; 7.2
        (include (eq credentials :include)))
    (when (or (eq methods :failure) (eq names :failure))                                       ; 7.3
      (return-from cors-preflight-verdict
        (values nil "4.8 step 7.3" "Allow-Methods or Allow-Headers does not parse")))
    ;; 7.4: only for the use-CORS-preflight flag, not set here.
    ;; 7.5: "request's method is not in methods": a plain byte comparison.
    (when (and (not (member method methods :test #'string=))
               (not (cors-safelisted-method-p method))
               (or include (not (member "*" methods :test #'string=))))
      (return-from cors-preflight-verdict
        (values nil "4.8 step 7.5"
                (format nil "method ~s is not in Allow-Methods ~:[(none)~;~:*~s~]~:[~; (* is no wildcard with credentials)~]"
                        method methods (and include (member "*" methods :test #'string=))))))
    ;; 7.6: Authorization must be listed by name; * never covers it.
    (loop for (name) in headers
          when (and (cors-non-wildcard-request-header-name-p name)
                    (not (member name names :test #'string-equal)))
            do (return-from cors-preflight-verdict
                 (values nil "4.8 step 7.6"
                         (format nil "~a is not listed by name in Allow-Headers ~:[(none)~;~:*~s~]" name names))))
    ;; 7.7: each CORS-unsafe name, byte-case-insensitive, or * without credentials.
    (loop for unsafe in (cors-unsafe-request-header-names headers)
          when (and (not (member unsafe names :test #'string-equal))
                    (or include (not (member "*" names :test #'string=))))
            do (return-from cors-preflight-verdict
                 (values nil "4.8 step 7.7"
                         (format nil "~a is not in Allow-Headers ~:[(none)~;~:*~s~]~:[~; (* is no wildcard with credentials)~]"
                                 unsafe names (and include (member "*" names :test #'string=))))))
    ;; 7.8-7.10: max-age, 5 when absent or failure.
    (let ((max-age (extract-header-list-values "access-control-max-age" response-headers :single t)))
      (values t "4.8 step 7.16"
              (format nil "methods and headers allowed, cached ~d s"
                      (if (integerp max-age) max-age 5))))))

;;; 4.1 step 14.1 and 2.2.6: which response headers a script can read ----------------

(defun header-readable-p (name credentials response-headers)
  "True when the CORS filtered response (2.2.6) shows header NAME: a
CORS-safelisted response-header name given the CORS-exposed header-name list
(4.1 step 14.1)."
  (let* ((exposed (extract-header-list-values "access-control-expose-headers" response-headers))
         (list (cond ((and (not (eq credentials :include)) (consp exposed)  ; 14.1.2
                           (member "*" exposed :test #'string=))
                      (mapcar #'car response-headers))
                     ((consp exposed) exposed)                              ; 14.1.3
                     (t '()))))
    (and (not (member name '("set-cookie" "set-cookie2") :test #'string-equal)) ; forbidden
         (or (member name '("cache-control" "content-language" "content-length" "content-type"
                            "expires" "last-modified" "pragma")
                     :test #'string-equal)
             (member name list :test #'string-equal))
         t)))

;;; The server side: 3.3.3, 3.3.4 and the background advice on caches ---------------

(defun serialized-origin-p (value)
  "RFC 6454 7.1 serialized-origin, as 3.3.4's origin-or-null uses it:
scheme \"://\" host [\":\" port]. No path, no list."
  (let ((sep (search "://" value)))
    (and sep (plusp sep)
         (every (lambda (c) (or (alpha-char-p c) (digit-char-p c) (find c "+-."))) (subseq value 0 sep))
         (let* ((rest (subseq value (+ sep 3)))
                (colon (position #\: rest))
                (host (subseq rest 0 colon))
                (port (and colon (subseq rest (1+ colon)))))
           (and (plusp (length host))
                (every (lambda (c) (or (alphanumericp c) (find c "-.[]"))) host)
                (or (null port) (and (plusp (length port)) (every #'digit-char-p port))))))))

(defun server-rule-failures (response-headers preflight-p cache-kind)
  "Rules the spec puts on the server's response, as a list of (section text).
CACHE-KIND is :VARIES (Access-Control-Allow-Origin depends on Origin), :STAR
(always *), or NIL (not checked: the app sets its own)."
  (let ((failures '())
        (allow (header-values "access-control-allow-origin" response-headers))
        (creds (header-get "access-control-allow-credentials" response-headers)))
    (flet ((fail (section control &rest args)
             (push (list section (apply #'format nil control args)) failures)))
      ;; 3.3.4: Access-Control-Allow-Origin = origin-or-null / wildcard, one value.
      (when allow
        (let ((v (format nil "~{~a~^, ~}" allow)))
          (unless (or (string= v "*") (string= v "null") (serialized-origin-p v))
            (fail "3.3.4" "Access-Control-Allow-Origin ~s is not one origin, null or *" v))))
      ;; 3.3.4: Access-Control-Allow-Credentials = %s"true".
      (when (and creds (string/= creds "true"))
        (fail "3.3.4" "Access-Control-Allow-Credentials ~s is not true" creds))
      ;; 3.3.3: methods, headers and max-age belong to preflight answers.
      (unless preflight-p
        (dolist (name '("access-control-allow-methods" "access-control-allow-headers"
                        "access-control-max-age"))
          (when (header-get name response-headers)
            (fail "3.3.3" "~a on a response that is not a preflight answer" name))))
      ;; Background reading, "CORS protocol and HTTP caches": Vary: Origin when
      ;; Allow-Origin depends on the request; for a static *, send * on every
      ;; response, CORS request or not.
      (unless preflight-p
        (case cache-kind
          (:varies
           (unless (member "origin" (loop for v in (header-values "vary" response-headers)
                                          append (split-commas v))
                           :test #'string-equal)
             (fail "caches" "Allow-Origin depends on Origin here, and this response has no Vary: Origin")))
          (:star
           (unless (equal (header-get "access-control-allow-origin" response-headers) "*")
             (fail "caches" "Allow-Origin is a static * here, and this response lacks it"))))))
    (nreverse failures)))

(defun server-notes (response-headers preflight-p)
  "Headers a browser ignores where they are (3.3.3): printed, not counted."
  (let ((notes '()))
    (when (and preflight-p (header-get "access-control-expose-headers" response-headers))
      (push "Access-Control-Expose-Headers on a preflight answer is unused (3.3.3 lists it for other responses)"
            notes))
    notes))
