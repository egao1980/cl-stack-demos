(in-package #:harness-demos-lisp-mcp-shared)

;;; lisp-mcp 0.22.0 (egao1980/lisp-mcp#118): one long-lived HTTP server on
;;; loopback for every client session, with /code and /image endpoints (the
;;; two stdio servers it replaces). The server runs in this image
;;; (LISP-MCP:SERVE-HTTP, as `lisp-mcp --transport http` does); the clients are
;;; mcp-protocol's streamable HTTP client over http-backend-async × libuv.
;;; Images are shell sessions (repl-backend-shell): what is shown is the
;;; server's bookkeeping, and a shell costs no memory.

(defvar *checks* '() "(claim . ok) of every CHECK, newest first.")
(defvar *token* "demo-token-not-a-secret-0123456789abcdef")
(defvar *port* nil)

(defvar *masks* '()
  "Spellings of the demo's temporary root, longest first. SAY prints each as
<tmp>/lisp-mcp-shared-*/ so the captured output carries no machine paths.")

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title "")
  (finish-output))

(defun mask (text)
  "TEXT with every spelling in *MASKS* replaced by <tmp>/lisp-mcp-shared-*/."
  (dolist (spelling *masks* text)
    (loop for at = (search spelling text)
          while at
          do (setf text (concatenate 'string (subseq text 0 at) "<tmp>/lisp-mcp-shared-*/"
                                     (subseq text (+ at (length spelling))))))))

(defun say (fmt &rest args)
  (let ((*print-readably* nil))
    (format t "  ~A~%" (mask (format nil "~?" fmt args))))
  (finish-output))

(defun check (claim ok)
  (push (cons claim (and ok t)) *checks*)
  (format t "  ~:[FAIL~;ok  ~] ~a~%" ok claim)
  (finish-output)
  ok)

(defun free-port ()
  (let* ((socket (usocket:socket-listen "127.0.0.1" 0 :reuse-address t))
         (port (usocket:get-local-port socket)))
    (usocket:socket-close socket)
    port))

(defmacro with-async-http (() &body body)
  "BODY with http-protocol's client on http-backend-async over a libuv loop."
  (let ((eb (gensym "EB")))
    `(let* ((,eb (event-backend-libuv:make-libuv-backend))
            (http-backend-async:*event-backend-maker* (lambda () ,eb))
            (event-protocol:*event-backend* ,eb))
       (event-protocol:with-event-loop-var ((event-protocol:make-event-loop ,eb))
         (let ((hp:*http-backend* (http-backend-async:make-async-backend)))
           ,@body)))))

(defun url (path)
  (format nil "http://127.0.0.1:~D~A" *port* path))

(defun connect (path &key (token *token*) root)
  "A new MCP session at PATH: what a client does on start and on a reconnect."
  (let ((client (mcp:mcp-connect :url (url path) :era :legacy :name "demo-client"
                                 :headers (append (and token `(("Authorization" . ,(format nil "Bearer ~A" token))))
                                                  (and root `(("Lisp-Mcp-Root" . ,(uiop:native-namestring root))))))))
    (mcp:mcp-initialize client)
    client))

(defun call (client tool &rest kvs)
  "tools/call TOOL; → the text, and true when the result is an error."
  (let ((result (mcp:call-tool client tool (apply #'mcp:json-object kvs) :timeout 60)))
    (values (format nil "~{~A~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))
            (eq t (gethash "isError" result)))))

(defun show (label text)
  (say "~A:" label)
  (dolist (line (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))
    (say "  | ~A" line)))

(defun session-id (client)
  (mcp-backend-streamable-http:transport-session-id (mcp:mcp-client-transport client)))

(defun raw (method path &key headers)
  "One plain request; → the status. HEADERS go out as given (Host too)."
  (hp:response-status
   (http:request method (url path)
                 :headers (append headers '(("Content-Type" . "application/json")
                                            ("Accept" . "application/json, text/event-stream")))
                 :content (if (eq method :post)
                              "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}"
                              nil))))

(defun bearer () `(("Authorization" . ,(format nil "Bearer ~A" *token*))))

(defun section-health ()
  (banner "1. One server, three endpoints")
  (say "GET /health -> ~A" (hp:response-status (http:request :get (url "/health"))))
  (let ((code (connect "/code")) (image (connect "/image")) (all (connect "/mcp")))
    (flet ((names (client) (mapcar #'mcp:mcp-tool-name (mcp:list-tools client))))
      (say "/code  tools: ~{~A~^ ~}" (names code))
      (say "/image tools: ~D (repl-*, debug-*, inspect, job-*, output-read)" (length (names image)))
      (say "/mcp   tools: ~D (both sets)" (length (names all)))
      (check "/code serves the source and edit tools, no repl"
             (and (member "edit" (names code) :test #'string=)
                  (not (member "repl-eval" (names code) :test #'string=))))
      (check "/image serves repl-spawn" (member "repl-spawn" (names image) :test #'string=)))))

(defun section-sessions ()
  (banner "2. Two sessions, one image name each")
  (let ((a (connect "/image")) (b (connect "/image")))
    (say "session A ~A..." (subseq (session-id a) 0 8))
    (say "session B ~A..." (subseq (session-id b) 0 8))
    (show "A repl-spawn shell name=img" (call a "repl-spawn" "backend" "shell" "name" "img"))
    (show "B repl-spawn shell name=img" (call b "repl-spawn" "backend" "shell" "name" "img"))
    (call a "repl-eval" "connection" "img" "code" "MARK=from-a")
    (call b "repl-eval" "connection" "img" "code" "MARK=from-b")
    (let ((in-a (call a "repl-eval" "connection" "img" "code" "echo $MARK"))
          (in-b (call b "repl-eval" "connection" "img" "code" "echo $MARK")))
      (show "A: echo $MARK in img" in-a)
      (show "B: echo $MARK in img" in-b)
      (check "the same name is two images, one per session"
             (and (search "from-a" in-a) (search "from-b" in-b))))
    (let ((listed (call a "repl-list")))
      (show "A repl-list" listed)
      (check "repl-list shows the other session's image with its owner" (search "Other sessions" listed)))
    (values a b)))

(defun end-session (client)
  "DELETE the session, as a client does when it goes away."
  (raw :delete "/image" :headers (append (bearer) `(("Mcp-Session-Id" . ,(session-id client))))))

(defun section-reconnect (a b)
  (banner "3. A reconnects: a new session takes its image back")
  (say "A goes away: DELETE its session -> ~A" (end-session a))
  (let* ((a2 (connect "/image"))
         (listed (call a2 "repl-list")))
    (say "A' is session ~A..." (subseq (session-id a2) 0 8))
    (show "A' repl-list" listed)
    (check "A's image is kept and listed as ended" (search "ended" listed))
    (multiple-value-bind (text error) (call a2 "repl-eval" "connection" "img" "code" "echo $MARK")
      (show "A' repl-eval connection=img before adopting" text)
      (check "another session's image is not reachable by name" error))
    (let* ((ended-line (find-if (lambda (line) (and (search "img" line) (search "ended" line)))
                                (uiop:split-string listed :separator '(#\Newline))))
           (label (and ended-line
                       (let ((start (+ (search "session " ended-line) 8)))
                         (subseq ended-line start (position #\, ended-line :start start))))))
      (show "A' repl-connect adopt=img" (call a2 "repl-connect" "adopt" "img"))
      (say "two sessions have an img: A' takes the ended one, ~A" label)
      (show (format nil "A' repl-connect adopt=~A/img" label)
            (call a2 "repl-connect" "adopt" (format nil "~A/img" label))))
    (let ((text (call a2 "repl-eval" "connection" "img" "code" "echo $MARK")))
      (show "A' echo $MARK in img" text)
      (check "after adopt it is the same image, state intact" (search "from-a" text)))
    (check "B's image is untouched"
           (search "from-b" (call b "repl-eval" "connection" "img" "code" "echo $MARK")))
    (call a2 "repl-disconnect" "connection" "img")
    (call b "repl-disconnect" "connection" "img")))

(defun section-guard (root)
  (banner "4. The guard")
  (let ((cases `(("a ping with the token" 200 ,(bearer))
                 ("no token" 401 ())
                 ("a wrong token" 401 (("Authorization" . "Bearer guess")))
                 ("a foreign Host (DNS rebinding)" 403 (,@(bearer) ("Host" . "evil.example:7391")))
                 ("a foreign Origin (a web page)" 403 (,@(bearer) ("Origin" . "https://evil.example")))
                 ("Lisp-Mcp-Root outside the server root" 403 (,@(bearer) ("Lisp-Mcp-Root" . "/"))))))
    (loop for (label want headers) in cases
          for got = (raw :post "/code" :headers headers)
          do (check (format nil "~A -> ~A (want ~A)" label got want) (eql got want))))
  (banner "5. Edits stay in the session's root")
  (let* ((project (merge-pathnames "proj-a/" root))
         (code (connect "/code" :root project)))
    (say "session root: Lisp-Mcp-Root ~A" (namestring project))
    (multiple-value-bind (text error) (call code "source-outline" "path" "src/a.lisp")
      (show "source-outline src/a.lisp" text)
      (check "a file in the session root is read" (not error)))
    (multiple-value-bind (text error)
        (call code "edit" "path" "../proj-b/b.lisp"
              "edits" (vector (mcp:json-object "op" "replace" "locator" "defun b" "code" "(defun b () :changed)")))
      (show "edit ../proj-b/b.lisp" text)
      (check "an edit outside the session root is refused" error))
    (check "proj-b is unchanged"
           (search ":b" (uiop:read-file-string (merge-pathnames "proj-b/b.lisp" root))))))

(defun section-several-roots (root)
  (banner "6. Several roots (0.23.0, lisp-mcp#127)")
  ;; --root given twice: what the Windows launcher does when $HOME is on C:
  ;; and the project on D:. The first root is the default.
  (let* ((home (merge-pathnames "home/" root))
         (work (merge-pathnames "work/" root))
         (*port* (free-port))
         (handle (lisp-mcp:serve-http (list (cons "/code" (lisp-mcp:make-lisp-mcp-server :root (list home work) :tools "code")))
                                      :port *port* :token *token*)))
    (say "roots: <tmp>/home/ (default), <tmp>/work/")
    (unwind-protect
         (progn
           (multiple-value-bind (text error) (call (connect "/code") "source-outline" "path" "notes.lisp")
             (show "no Lisp-Mcp-Root: source-outline notes.lisp" text)
             (check "no Lisp-Mcp-Root: paths resolve in the first root" (not error)))
           (multiple-value-bind (text error)
               (call (connect "/code" :root (merge-pathnames "proj/" work)) "source-outline" "path" "w.lisp")
             (show "Lisp-Mcp-Root <tmp>/work/proj: source-outline w.lisp" text)
             (check "a session root inside the second root is accepted" (not error)))
           (let ((got (raw :post "/code" :headers `(,@(bearer) ("Lisp-Mcp-Root" . ,(uiop:native-namestring root))))))
             (check (format nil "Lisp-Mcp-Root the roots' common parent -> ~A (want 403)" got) (eql got 403))))
      (http-server-protocol:stop handle))))

(defun make-root ()
  (let ((root (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "lisp-mcp-shared-~36R/" (random (expt 36 6) (make-random-state t)))
                                (uiop:temporary-directory)))))
    (dolist (file '(("proj-a/src/a.lisp" "(defun a () :a)") ("proj-b/b.lisp" "(defun b () :b)")
                    ("home/notes.lisp" "(defun note () :home)") ("work/proj/w.lisp" "(defun w () :work)")))
      (let ((path (merge-pathnames (first file) root)))
        (ensure-directories-exist path)
        (with-open-file (out path :direction :output :if-exists :supersede)
          (write-line (second file) out))))
    root))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *checks* '())
  (let* ((root (make-root))
         (*port* (free-port))
         (*masks* (sort (remove-duplicates
                         (loop for path in (list root (truename root))
                               collect (namestring path)
                               collect (uiop:native-namestring path))
                         :test #'string=)
                        #'> :key #'length))
         (servers (list (cons "/mcp" (lisp-mcp:make-lisp-mcp-server :root root))
                        (cons "/code" (lisp-mcp:make-lisp-mcp-server :root root :tools "code"))
                        (cons "/image" (lisp-mcp:make-lisp-mcp-server :root root :tools "image"))))
         (handle (lisp-mcp:serve-http servers :port *port* :token *token*)))
    (banner (format nil "lisp-mcp ~A on 127.0.0.1:~D (root ~A)"
                    (asdf:component-version (asdf:find-system "lisp-mcp")) *port* "<tmp>/lisp-mcp-shared-*"))
    (unwind-protect
         (with-async-http ()
           (section-health)
           (multiple-value-bind (a b) (section-sessions)
             (section-reconnect a b))
           (progn (section-guard root) (section-several-roots root)))
      (http-server-protocol:stop handle)
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))
    (let ((failed (count nil *checks* :key #'cdr)))
      (banner (format nil "~D checks, ~D failed" (length *checks*) failed))
      (zerop failed))))
