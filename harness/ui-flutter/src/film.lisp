;;;; The web shell in a browser window, for record-web.ps1, which films that window:
;;;; FILM-WEB-SHELL serves two gallery programs, each on its port, opens the page of the
;;;; one and then of the other in a window of its own, and clicks and types in it over the
;;;; browser's DevTools protocol. Section 9 of the demo does the same without a window.

(in-package #:harness-demos-ui-flutter)

(defparameter *film-title* "ui-flutter web shell (film)"
  "The title of the window until the film runs: ffmpeg finds the window by it.")

(defparameter *film-browser-options*
  '("--window-size=720,560" "--window-position=80,80" "--disable-extensions"
    ;; ffmpeg copies the window's own surface with GDI, which is black when a GPU or
    ;; DirectComposition draws the window.
    "--disable-gpu" "--disable-gpu-compositing" "--disable-direct-composition"
    ;; The page goes on drawing with another window in front of it.
    "--disable-backgrounding-occluded-windows"
    "--disable-features=CalculateNativeWinOcclusion")
  "The options of the browser that is filmed.")

(defun film-go-file ()
  "The file that is there while the film runs. record-web.ps1 makes and removes it."
  (asdf:system-relative-pathname "harness-demos-ui-flutter" "FILM-GO"))

(defun call-with-program-served (name port function &rest endpoint-options)
  "Call FUNCTION with a run of the gallery program NAME, its endpoint and the web shell
served for it on PORT."
  (let* ((run (headless:make-headless-ui (gallery:gallery-program name)))
         (endpoint (apply #'wire:make-wire-endpoint run endpoint-options)))
    (unwind-protect
         (ufl:with-served-shell (served endpoint :port port)
           (funcall function run endpoint served))
      (ui:ui-stop run))))

(defun linger (run seconds)
  "Step RUN for SECONDS, so that a viewer can see what the page shows."
  (let ((end (+ (get-internal-real-time) (* seconds internal-time-units-per-second))))
    (run-until "the pause ends" run '() (lambda () (>= (get-internal-real-time) end))
               :timeout (+ seconds 5))))

(defun await-page-text (run page text)
  "Step RUN until PAGE shows TEXT."
  (run-until text run '() (lambda () (search text (page-text page))))
  (out "FILM: ~A" text))

(defun type-into (run page label text)
  "Click the text field LABEL of PAGE and type TEXT, a character at a time."
  (tap run page "input" label)
  ;; Flutter sets the field up after it has the focus, its font with the rest, and empties
  ;; it then: what is typed before that is lost.
  (run-until label run '()
             (lambda ()
               (and (equal label (browser:eval-js page "document.activeElement.getAttribute('aria-label')"))
                    (browser:eval-js page "document.activeElement.style.fontSize !== ''"))))
  (loop for character across text
        do (browser:cdp-call page "Input.insertText" (list :text (string character)))
           (linger run 0.15)))

(defun open-in (page run endpoint served)
  "An empty window, then the page of SERVED in it, which attaches to RUN with nothing typed."
  (browser:navigate page "about:blank")
  (linger run 3/2)
  (browser:navigate page (ufl:served-shell-url served))
  (run-until "the page attaches" run '() (lambda () (attached-p run endpoint)) :timeout 60)
  (enable-semantics run page))

(defun film-counter (run page)
  "Four clicks on + and one on -."
  (await-page-text run page "Count: 0")
  (linger run 2)
  (loop for (label text) in '(("+" "Count: 1") ("+" "Count: 2") ("+" "Count: 3")
                              ("+" "Count: 4") ("-" "Count: 3"))
        do (tap run page "[role=button]" label)
           (await-page-text run page text)
           (linger run 1)))

(defun film-form (run page)
  "The form is filled in and saved."
  (await-page-text run page "Not saved")
  (linger run 1)
  (type-into run page "Name" "Ada")
  (linger run 1/2)
  (type-into run page "Age" "36")
  (linger run 1/2)
  (tap run page "[role=checkbox]" "Newsletter")
  (linger run 1)
  (tap run page "[role=button]" "Save")
  (await-page-text run page "Saved Ada, 36, on, red")
  (linger run 3))

(defun film-pages (page counter form)
  "What the film shows in the browser PAGE. COUNTER and FORM: lists of a run, its endpoint
and its served shell."
  (let ((go-file (film-go-file)))
    (destructuring-bind (run endpoint served) counter
      (run-until "the page attaches" run '() (lambda () (attached-p run endpoint)) :timeout 60)
      (out "FILM: ready")
      (finish-output)
      (run-until "the film starts" run '()
                 (lambda ()
                   ;; Again and again: Flutter sets the title of its own when it is ready.
                   (browser:eval-js page (format nil "document.title = ~S; true" *film-title*))
                   (probe-file go-file))
                 :timeout 120)
      (open-in page run endpoint served)
      (film-counter run page))
    (destructuring-bind (run endpoint served) form
      (open-in page run endpoint served)
      (film-form run page)
      (out "FILM: done")
      (finish-output)
      (run-until "the film ends" run '() (lambda () (not (probe-file go-file)))
                 :timeout 60))))

(defun film-web-shell (&key (web-build ufl:*web-build*) (port 7472))
  "Show the page in a window of its own, wait until FILM-GO is there, then act; at the end
wait until FILM-GO is gone. The counter is served on PORT and the form on the next one.
Everything is closed again, and the browser's profile, a temporary one, is deleted. Prints
lines that begin with FILM."
  (let ((ufl:*web-build* web-build))
    (call-with-program-served
     :counter port
     (lambda (&rest counter)
       (call-with-program-served
        :form (1+ port)
        (lambda (&rest form)
          ;; --app: a window without tabs and address bar
          (browser:with-browser (page :headless nil :args *film-browser-options*
                                      :url (format nil "--app=~A"
                                                   (ufl:served-shell-url (third counter))))
            (film-pages page counter form))))))))

(defun transcript-file ()
  "What the Lisp side did, for ffmpeg to draw below the page. record-web.ps1 removes it."
  (asdf:system-relative-pathname "harness-demos-ui-flutter" "FILM-TEXT"))

(defun write-transcript (lines)
  "LINES, the newest first, as the text of TRANSCRIPT-FILE: the last six. ffmpeg reads the file
for every picture, so it is replaced as a whole, again when ffmpeg has it open."
  (let ((new (make-pathname :type "new" :defaults (transcript-file))))
    (with-open-file (out new :direction :output :if-exists :supersede)
      (format out "~{~A~%~}" (reverse (subseq lines 0 (min 6 (length lines))))))
    (loop repeat 50
          until (ignore-errors (uiop:rename-file-overwriting-target new (transcript-file)) t)
          do (sleep 1/50)
          finally (when (probe-file new) (error "~A cannot be replaced" (transcript-file))))))

(defun film-pairing-page (page run served store)
  "A typed code pairs, its credential is revoked and the page told so; then a code in the URL,
which waits for Connect."
  (let ((lines '()))
    (labels ((told (form value)
               (push form lines)
               (push (format nil "  => ~S" value) lines)
               (write-transcript lines))
             (tell-names ()
               (told "(mapcar #'credential-name (list-credentials store))"
                     (mapcar #'wire:credential-name (wire:list-credentials store))))
             (end-credential (id)
               (told (format nil "(revoke-credential store ~D)" id)
                     (wire:credential-state (wire:revoke-credential store id)))
               (await-page-text run page "Credential revoked")
               (linger run 3)))
      (browser:navigate page "about:blank")
      (browser:navigate page (ufl:served-shell-url served))
      (enable-semantics run page)
      (await-page-text run page "Refused: token")
      (linger run 2)
      (let ((code (wire:issue-pairing-code store "tablet")))
        (told "(issue-pairing-code store \"tablet\")" code)
        (linger run 2)
        (type-into run page "Pairing code (if the run shows one)" code)
        (linger run 1)
        (tap run page "[role=button]" "Connect"))
      (await-page-text run page "Count: 0")
      (tell-names)
      (linger run 2)
      (loop for text in '("Count: 1" "Count: 2")
            do (tap run page "[role=button]" "+")
               (await-page-text run page text)
               (linger run 1))
      (end-credential 1)
      (let ((url (wire:pairing-url (ufl:served-shell-url served)
                                   (wire:issue-pairing-code store "link"))))
        (told "(pairing-url page (issue-pairing-code store \"link\"))" url)
        (linger run 2)
        (browser:navigate page "about:blank")
        (browser:navigate page url))
      (enable-semantics run page)
      (await-page-text run page "Nothing is sent until you press Connect.")
      (told "location.href   ; of the page, now" (browser:eval-js page "location.href"))
      (linger run 3)
      ;; Still the first credential alone: the link has paired nothing.
      (tell-names)
      (assert (= 1 (length (wire:list-credentials store))))
      (linger run 3)
      (tap run page "[role=button]" "Connect")
      (await-page-text run page "Count: 2")
      (tell-names)
      (linger run 3)
      (end-credential 2)
      (assert (every (lambda (credential) (eq :revoked (wire:credential-state credential)))
                     (wire:list-credentials store))))))

(defun film-pairing (&key (web-build ufl:*web-build*) (port 7472))
  "As FILM-WEB-SHELL, the page of the counter behind a credential store: it pairs. What the Lisp
side did is in TRANSCRIPT-FILE. The codes that are seen are spent, and their credentials revoked,
by the end."
  (let ((ufl:*web-build* web-build)
        (store (wire:make-credential-store))
        (go-file (film-go-file)))
    (write-transcript '("; the Lisp side"))
    (call-with-program-served
     :counter port
     (lambda (run endpoint served)
       (declare (ignore endpoint))
       (browser:with-browser (page :headless nil :args *film-browser-options*
                                   :url (format nil "--app=~A" (ufl:served-shell-url served)))
         ;; Flutter gives the window a title of its own while it starts.
         (enable-semantics run page)
         (await-page-text run page "Refused: token")
         (out "FILM: ready")
         (finish-output)
         (run-until "the film starts" run '()
                    (lambda ()
                      (browser:eval-js page (format nil "document.title = ~S; true" *film-title*))
                      (probe-file go-file))
                    :timeout 120)
         (film-pairing-page page run served store)
         (out "FILM: done")
         (finish-output)
         (run-until "the film ends" run '() (lambda () (not (probe-file go-file)))
                    :timeout 60)))
     :credentials store)))
