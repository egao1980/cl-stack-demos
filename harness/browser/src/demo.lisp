(in-package #:harness-demos-browser)

;;;; browser-protocol 0.5.0 against a real headless Chrome: the Playwright /
;;;; Selenium jobs from the python-to-cl page (launch, goto that waits for the
;;;; page, evaluate, screenshot, PDF), and the three fixes behind it:
;;;; browser-protocol#1 (stack JSON and base64), #2 (launch, replies by id,
;;;; navigate waits) and #3 (*browser-backend* for the NIL-backend methods).
;;;; Every result with a known answer is checked: RUN-DEMOS returns NIL when one
;;;; differs or a section stops on an error.

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun shown (text)
  "TEXT with the home and temporary directories replaced by ~ and <tmp>."
  (let ((text (princ-to-string text)))
    (flet ((swap (from to)
             (let ((from (string-right-trim "/" from)))
               (loop for at = (search from text)
                     while (and at (plusp (length from)))
                     do (setf text (concatenate 'string (subseq text 0 at) to
                                                (subseq text (+ at (length from)))))))))
      (swap (namestring (uiop:temporary-directory)) "<tmp>")
      (swap (namestring (user-homedir-pathname)) "~")
      text)))

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun para (&rest lines)
  (format t "~&~{~a~%~}~%" lines))

(defun show (label value)
  (format t "~&  ~38a ~a~%" label (shown value)))

(defun check (label got expected &key (test #'equal))
  (incf *checks*)
  (let ((ok (funcall test got expected)))
    (unless ok (incf *mismatches*))
    (format t "~&  ~:[MISMATCH~;ok      ~] ~a: ~a~:[ (want ~a)~;~*~]~%"
            ok label (shown (prin1-to-string got)) ok (prin1-to-string expected))
    ok))

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (format t "~&  SECTION FAILED: ~a: ~a~%" (type-of c) (shown c))))))

(defun seconds-since (start)
  (/ (round (* 10 (/ (- (get-internal-real-time) start) internal-time-units-per-second))) 10.0))

(defparameter *chrome-navigate-reply*
  "{\"id\":1,\"result\":{\"frameId\":\"13AAB0BE9ACCA194BE5D8B66BD278795\",\"loaderId\":\"B5DEC2C3688A1476E494B6B15132FBA5\",\"isDownload\":false}}"
  "Chrome's Page.navigate reply, verbatim (browser-protocol#1).")

(defun png-size (octets)
  "Width and height from a PNG's IHDR chunk."
  (flet ((u32 (at) (reduce (lambda (acc b) (+ (* acc 256) b)) (subseq octets at (+ at 4)))))
    (list (u32 16) (u32 20))))

(defun demo-chrome-json ()
  (section "1. Chrome's JSON and base64 go through the stack (#1)"
    (para "0.1.0 parsed CDP JSON with a private parser whenever no json-protocol backend"
          "was bound, and that parser could not read `false`: Chrome's Page.navigate reply"
          "(\"isDownload\":false) failed with \"bad JSON false\". 0.2.0 depends on"
          "json-protocol + json-backend-jzon and encoding-protocol; the private parser and"
          "base64 are gone.")
    (let* ((msg (b:decode-cdp-message *chrome-navigate-reply*))
           (result (b:cdp-message-result msg)))
      (show "decode-cdp-message →" (type-of msg))
      (check "frameId" (gethash "frameId" result) "13AAB0BE9ACCA194BE5D8B66BD278795")
      (multiple-value-bind (value present) (gethash "isDownload" result)
        (check "isDownload (false → NIL, present)" (list value present) '(nil t))))
    (check "null → :NULL"
           (gethash "x" (b:cdp-message-result (b:decode-cdp-message "{\"id\":2,\"result\":{\"x\":null}}")))
           :null)
    (check "symbols gone: %PARSE-JSON %BASE64-DECODE"
           (loop for name in '("%PARSE-JSON" "%BASE64-ENCODE" "%BASE64-DECODE")
                 for s = (find-symbol name :browser-protocol)
                 count (and s (fboundp s)))
           0)
    (handler-case (b:decode-cdp-message "{\"id\":")
      (b:browser-error (c)
        (show "malformed JSON →" (type-of c))
        (check "its cause is a json-protocol condition"
               (typep (b:browser-error-cause c) 'json-protocol:json-error) t)))))

(defun demo-launch (browser)
  (section "2. Launch: chromium.launch() + new_page() (#2)"
    (para "LAUNCH-BROWSER starts the browser headless with --remote-debugging-port=0 and a"
          "temporary --user-data-dir in its own process group, reads the port from"
          "DevToolsActivePort, opens the browser websocket (ws-protocol) and attaches to the"
          "page with a flattened session: one socket, page commands carry the sessionId.")
    (show "find-browser-executable" (b:find-browser-executable))
    (show "process alive-p" (stack-process:alive-p (b:chrome-browser-process browser)))
    (show "profile" (b:chrome-browser-profile browser))
    (show "browser websocket"
          (let ((url (b:cdp-ws-url browser)))
            (subseq url 0 (or (search "/devtools/" url) (length url)))))
    (show "session id (flatten)" (format nil "~a… (~d chars)"
                                          (subseq (b:cdp-session-id browser) 0 8)
                                          (length (b:cdp-session-id browser))))
    (show "user agent" (b:eval-js browser "navigator.userAgent"))
    (check "connected" (b::cdp-connected-p browser) t)))

(defun demo-replies-by-id (browser)
  (section "3. Replies are matched by id while events arrive (#2)"
    (para "CONNECT-BROWSER sent Target.setDiscoverTargets; Chrome answers with a"
          "Target.targetCreated event per target before the reply. 0.1.0 took the first event"
          "as the reply and every later EVAL-JS read the next event (NIL, NIL, NIL). 0.2.0"
          "reads until the reply with its id and keeps the events in a bounded buffer.")
    (let ((created (loop for event = (handler-case
                                         (b:wait-for-cdp-event browser "Target.targetCreated" :timeout 0)
                                       (b:browser-timeout () nil))
                         while event
                         collect (gethash "type" (gethash "targetInfo" event)))))
      (show "Target.targetCreated events buffered" (format nil "~d: ~{~a~^, ~}" (length created) created))
      (check "at least the page" (and (member "page" created :test #'equal) t) t))
    (check "eval-js 1+1, 2+2, 3+3"
           (list (b:eval-js browser "1+1") (b:eval-js browser "2+2") (b:eval-js browser "3+3"))
           '(2 4 6))))

(defun demo-navigate (browser)
  (section "4. NAVIGATE waits for the page (#2)"
    (para "Playwright's page.goto waits for `load` by default. NAVIGATE now takes"
          ":wait-until (:load, :domcontentloaded, :commit) and :timeout; it sends Page.enable"
          "once and waits for the load event of the new loader.")
    (b:navigate browser "data:text/html,<title>fast</title><h1>hello</h1>")
    (check "default (:load): readyState" (b:eval-js browser "document.readyState") "complete")
    (check "title" (b:eval-js browser "document.title") "fast")
    (let ((slow "data:text/html,<title>slow</title><img src='http://10.255.255.1/never.png'>")
          (start (get-internal-real-time)))
      (para ""
            "A page whose image never arrives (10.255.255.1 does not answer): DOMContentLoaded"
            "fires at once, load does not.")
      (b:navigate browser slow :wait-until :domcontentloaded)
      (show ":domcontentloaded returned after" (format nil "~,1fs" (seconds-since start)))
      (check ":domcontentloaded: readyState" (b:eval-js browser "document.readyState") "interactive")
      (setf start (get-internal-real-time))
      (handler-case (progn (b:navigate browser slow :timeout 2)
                           (check ":load with :timeout 2 signals" :returned 'b:browser-timeout))
        (b:browser-timeout (c)
          (show ":load, :timeout 2 →" (format nil "~a after ~,1fs" (type-of c) (seconds-since start)))
          (show "message" c)
          (check "browser-error-url" (b:browser-error-url c) slow))))
    (b:navigate browser "about:blank")
    (b:navigate browser "about:blank#part")
    (check "#fragment (same document, no load event)" (b:eval-js browser "location.hash") "#part")
    (handler-case (progn (b:navigate browser "http://no-such-host.invalid/")
                         (check "unresolvable host signals" :returned 'b:browser-error))
      (b:browser-error (c)
        (show "unresolvable host →" (type-of c))
        (check "message names Chrome's errorText"
               (and (search "ERR_NAME_NOT_RESOLVED" (princ-to-string c)) t) t)))))

(defun demo-navigate-own-document (browser)
  (section "4b. NAVIGATE waits for its own document (#2, round 3)"
           (para "After a :commit or :domcontentloaded navigation, that page's load event is still"
                 "unread when the next NAVIGATE starts. PR #4's round-2 build took it as the next"
                 "page's load. NAVIGATE now follows the main frame's documents (Page.frameNavigated"
                 "and its loaderId) and waits for the one its own navigation committed.")
           (b:navigate browser "data:text/html,<title>one</title>" :wait-until :commit)
           (b:navigate browser "data:text/html,<title>two</title><p>2</p>")
           (check "navigate(one, :commit), then navigate(two): readyState and title"
                  (list (b:eval-js browser "document.readyState") (b:eval-js browser "document.title"))
                  '("complete" "two"))
           (let ((slow "data:text/html,<title>slow</title><img src='http://10.255.255.1/never.png'>")
                 (start nil))
             (b:navigate browser "data:text/html,<title>three</title>" :wait-until :domcontentloaded)
             (sleep 0.5)
             (para ""
                   "navigate(three, :domcontentloaded), 0.5 s, then navigate(slow, :timeout 2), whose"
                   "image never arrives: three's load event must not end it.")
             (setf start (get-internal-real-time))
             (handler-case (progn (b:navigate browser slow :timeout 2)
                             (check "navigate(slow) after three signals" :returned 'b:browser-timeout))
               (b:browser-timeout (c)
                 (show "navigate(slow) →" (format nil "~a after ~,1fs" (type-of c) (seconds-since start)))
                 (show "message" c)
                 (check "readyState of slow" (b:eval-js browser "document.readyState") "interactive")))
             (let ((titles (loop for n below 6
                                 for wait = (if (evenp n) :commit :load)
                                 do (b:navigate browser (format nil "data:text/html,<title>t~d</title>" n)
                                                :wait-until wait)
                                 when (eq wait :load)
                                   collect (b:eval-js browser "document.title"))))
               (check "six navigations, :commit and :load in turn: title after each :load"
                      titles '("t1" "t3" "t5"))))))

(defun demo-events (browser)
  (section "5. Events: ON-CDP-EVENT and WAIT-FOR-CDP-EVENT"
           (para "Handlers run on the reading thread for every event read while a command or a"
                 "wait reads. Events are also kept in a bounded buffer, and WAIT-FOR-CDP-EVENT"
                 "takes the oldest matching one from it first, so an event that came in during the"
                 "previous command is not missed. :test narrows the wait.")
           (let ((logged '()))
             (flet ((message (params) (gethash "value" (aref (gethash "args" params) 0))))
               (b:cdp-call browser "Runtime.enable")
               (b:on-cdp-event browser "Runtime.consoleAPICalled"
                               (lambda (params) (push (message params) logged)))
               (check "eval-js \"console.log('hello from the page'), 42\""
                      (b:eval-js browser "console.log('hello from the page'), 42") 42)
               (check "the handler saw the console event" (reverse logged) '("hello from the page"))
               (b:eval-js browser "setTimeout(() => console.log('later'), 300), 0")
               (check "wait-for-cdp-event: the buffered one first"
                      (message (b:wait-for-cdp-event browser "Runtime.consoleAPICalled" :timeout 5))
                      "hello from the page")
               (let* ((start (get-internal-real-time))
                      (params (b:wait-for-cdp-event browser "Runtime.consoleAPICalled"
                                                    :timeout 5
                                                    :test (lambda (p) (equal "later" (message p))))))
                 (show "the :test wait returned after" (format nil "~,1fs" (seconds-since start)))
                 (check "its message" (message params) "later"))
               (check "the handler saw both" (reverse logged) '("hello from the page" "later"))
               (b:off-cdp-event browser "Runtime.consoleAPICalled")))))

(defun output-file (name)
  (ensure-directories-exist (asdf:system-relative-pathname "harness-demos-browser" "output/"))
  (asdf:system-relative-pathname "harness-demos-browser" (concatenate 'string "output/" name)))

(defun save (name octets)
  "Write OCTETS to output/NAME and print where."
  (with-open-file (o (output-file name) :direction :output :element-type '(unsigned-byte 8)
                                        :if-exists :supersede)
    (write-sequence octets o))
  (show (format nil "saved output/~a" name) (format nil "~:d bytes" (length octets))))

(defun html-url (html)
  "A data: URL for the HTML string, percent-encoded by encoding-protocol."
  (concatenate 'string "data:text/html;charset=utf-8," (stack-encoding:percent-encode html)))

(defun demo-octets (browser)
  (section "6. Screenshots: viewport, :full-page, :selector"
    (para "SCREENSHOT returns PNG octets (base64 decoded by encoding-protocol). With no options"
          "it is the viewport; :full-page t is the whole scrollable page; :selector is the"
          "box of the first element it matches. The page is 1,600 CSS px tall with a"
          "320 × 160 card.")
    (b:navigate browser (html-url "<title>shot</title><body style='margin:0;background:#334'><div style='height:1600px'><div id='card' style='position:absolute;left:40px;top:60px;width:320px;height:160px;background:#e07a1f;color:#fff;font:24px sans-serif;padding:0;box-sizing:border-box'>browser-protocol 0.4.0</div></div></body>"))
    (let ((client-width (b:eval-js browser "document.documentElement.clientWidth"))
          (png (b:screenshot browser)))
      (show "clientWidth (less the scrollbar)" client-width)
      (show "viewport" (format nil "~:d bytes, ~{~d×~d~} px" (length png) (png-size png)))
      (check "PNG signature" (coerce (subseq png 0 4) 'list) '(137 80 78 71))
      (let ((full (b:screenshot browser :full-page t)))
        (show ":full-page t" (format nil "~:d bytes, ~{~d×~d~} px" (length full) (png-size full)))
        (check ":full-page height is the page's 1600 px" (second (png-size full)) 1600)
        (check ":full-page width is the page's clientWidth" (first (png-size full)) client-width)
        (let ((after (b:eval-js browser "document.documentElement.clientWidth")))
          (show "clientWidth after the :full-page shot"
                (if (eql after client-width)
                    after
                    (format nil "~a: the scrollbar is gone until the next navigate (browser-protocol#23)" after))))
        (save "full-page.png" full)))
    (let ((card (b:screenshot browser :selector "#card")))
      (show ":selector \"#card\"" (format nil "~:d bytes, ~{~d×~d~} px" (length card) (png-size card)))
      (check ":selector size is the card's" (png-size card) '(320 160))
      (save "card.png" card))
    (handler-case (b:screenshot browser :selector "#nope")
      (b:browser-error (c)
        (show ":selector \"#nope\" →" (type-of c))
        (check "no element is a BROWSER-ERROR" (and (search "no element" (princ-to-string c)) t) t)))
    (show "dom-snapshot" (let ((dom (b:dom-snapshot browser)))
                           (subseq dom (search "<div id" dom) (+ (search "</div>" dom) 6))))))

;;; 6b. print-pdf ---------------------------------------------------------------

(defparameter *document*
  "<!doctype html><html><head><meta charset='utf-8'><title>print-pdf demo</title>
<style>
 body { margin: 0; font: 12pt Helvetica, Arial, sans-serif; }
 .band { height: 1in; background: #1f4e8c; color: #fff; padding: 0 .25in; line-height: 1in; font-size: 20pt; }
 .box { position: absolute; left: 1in; top: 3in; width: 2in; height: 2in; background: #e07a1f; }
 .next { break-before: page; }
</style></head><body>
<div class='band'>Invoice 2026-12</div>
<p>Printed by browser-protocol print-pdf on headless Chrome.</p>
<div class='box'></div>
<div class='next'><p>Page two: terms and notes.</p></div>
</body></html>"
  "A two-page document: a blue band, an orange 2 in box at (1 in, 3 in) of the
content box, a page break.")

(defparameter *a5-document*
  "<!doctype html><title>a5</title><style>@page { size: A5; margin: 0 }</style><p>An A5 page from CSS @page.</p>")

(defun pdf-pages (pdf)
  "Each page of the PDF octets as (width height) in points: render-page at 72 dpi
(doc-extract-backend-pdf), one pixel a point."
  (loop for i below (getf (dx:extract-metadata (pdf:make-pdf-doc-extract-backend) pdf :format :pdf)
                          :page-count)
        collect (let ((image (pdf:render-page pdf i :dpi 72 :format :gray)))
                  (list (stack-image:image-width image) (stack-image:image-height image)))))

(defun mm (points) (round (* points 25.4) 72))

(defun show-pages (label pdf)
  (let ((pages (pdf-pages pdf)))
    (show label (format nil "~:d bytes, ~d page~:p: ~{~{~d × ~d pt~}~^, ~}~@[ (~{~d × ~d mm~})~]"
                        (length pdf) (length pages) pages
                        (and pages (mapcar #'mm (first pages)))))
    pages))

(defun near (got want)
  "Every number in GOT within 1 of WANT's (Chrome rounds paper sizes)."
  (flet ((flat (x) (if (consp (first x)) (reduce #'append x) x)))
    (and (= (length got) (length want))
         (every (lambda (g w) (<= (abs (- g w)) 1)) (flat got) (flat want)))))

(defun demo-print-pdf (browser)
  (section "6b. PRINT-PDF: paper size, margins, backgrounds (0.4.0)"
    (para "0.2.0's PRINT-PDF took no options, so every PDF was Chrome's Letter with no"
          "backgrounds (browser-protocol#5). 0.4.0 adds :page-size (:a3 :a4 :a5 :letter"
          ":legal :tabloid), :margins (inches: one number or top right bottom left),"
          ":prefer-css-page-size, :print-background and the rest of Page.printToPDF."
          "The paper is read back from each PDF with doc-extract-backend-pdf: page count"
          "from extract-metadata, size from render-page at 72 dpi (one pixel a point).")
    (b:navigate browser (html-url *document*))
    (let ((pdf (b:print-pdf browser)))
      (check "no options: Chrome's Letter, 612 × 792 pt" (pdf-pages pdf) '((612 792) (612 792))
             :test #'near))
    (let ((pdf (b:print-pdf browser :page-size :a4 :margins 0.5 :print-background t)))
      (show "options" ":page-size :a4 :margins 0.5 :print-background t")
      (check "A4 on both pages, 595 × 842 pt" (show-pages "print-pdf" pdf) '((595 842) (595 842))
             :test #'near)
      (let ((text (dx:extract-text (pdf:make-pdf-doc-extract-backend) pdf :format :pdf)))
        (check "extract-text finds the band's text" (and (search "Invoice 2026-12" text) t) t)
        (check "and page two's" (and (search "Page two" text) t) t))
      (check "PDF header" (map 'string #'code-char (subseq pdf 0 5)) "%PDF-")
      (let ((info (first (dx:extracted-document-pages
                          (dx:extract-document (pdf:make-pdf-doc-extract-backend) pdf :format :pdf)))))
        (show "extract-document page-info width"
              (handler-case (dx:page-info-width info)
                (unbound-slot () "unset (doc-extract-backend-pdf#22)"))))
      (save "page.pdf" pdf))
    (check ":page-size :a4 :landscape t: 842 × 595 pt"
           (first (pdf-pages (b:print-pdf browser :page-size :a4 :landscape t))) '(842 595)
           :test #'near)
    (check ":paper-width 4 :paper-height 6 (inches): 288 × 432 pt"
           (first (pdf-pages (b:print-pdf browser :paper-width 4 :paper-height 6))) '(288 432)
           :test #'near)
    (b:navigate browser (html-url *a5-document*))
    (check "@page { size: A5 } without :prefer-css-page-size: Letter"
           (pdf-pages (b:print-pdf browser)) '((612 792)) :test #'near)
    (let ((pdf (b:print-pdf browser :prefer-css-page-size t)))
      (check "with :prefer-css-page-size t: A5, 420 × 595 pt" (pdf-pages pdf) '((420 595))
             :test #'near)
      (save "a5-from-css.pdf" pdf))
    (dolist (bad '((:page-size :b5) (:margins (1 0.5))))
      (handler-case (progn (apply #'b:print-pdf browser bad)
                           (check (format nil "~s refused" bad) :printed :browser-error))
        (b:browser-error (c)
          (show (format nil "~s →" bad) (princ-to-string c))
          (check (format nil "~s is a BROWSER-ERROR" bad) (type-of c) 'b:browser-error))))))

(defun demo-route (browser)
  (section "7. page.route: commands from an event handler (#2, round 2)"
           (para "Playwright's page.route(\"**/*\", r => r.continue_()) is Fetch.enable plus a"
                 "Fetch.requestPaused handler that sends Fetch.continueRequest. The handler runs"
                 "inside the read of whatever command or wait read the event, and Chrome pauses a"
                 "page's images in a burst, so the handlers nest. In PR #4's first build the"
                 "innermost command dropped the other replies and buffered the load event after"
                 "NAVIGATE had stopped looking: \"1 of 6 requests continued\", then BROWSER-TIMEOUT."
                 "Now whoever reads files what it reads: each reply goes to the command waiting"
                 "for its id, each event to the buffer that waits look at again after every message.")
           (let ((continued 0)
                 (page (format nil "data:text/html,<title>route</title>~{<img src='http://127.0.0.1:9/~d.png'>~}"
                               '(0 1 2 3 4 5))))
             (b:cdp-call browser "Fetch.enable"
                         (let ((h (make-hash-table :test 'equal))
                               (pattern (make-hash-table :test 'equal)))
                           (setf (gethash "urlPattern" pattern) "*"
                                 (gethash "patterns" h) (vector pattern))
                           h))
             (b:on-cdp-event browser "Fetch.requestPaused"
                             (lambda (params)
                               (let ((h (make-hash-table :test 'equal)))
                                 (setf (gethash "requestId" h) (gethash "requestId" params))
                                 (b:cdp-call browser "Fetch.continueRequest" h))
                               (incf continued)))
             (unwind-protect
                 (let ((start (get-internal-real-time)))
                   (check "navigate to a page with six images, every request routed"
                          (b:navigate browser page :timeout 10) page)
                   (show "navigate took" (format nil "~,1fs" (seconds-since start)))
                   (show "requests the handler continued" continued)
                   (check "at least the six images" (>= continued 6) t)
                   (check "readyState" (b:eval-js browser "document.readyState") "complete"))
               (b:off-cdp-event browser "Fetch.requestPaused")
               (b:cdp-call browser "Fetch.disable")))))

(defun demo-js-values (browser)
  (section "8. JavaScript values: page.evaluate (#1, round 2)"
           (para "EVAL-JS maps the RemoteObject that Runtime.evaluate returns. In PR #4's first"
                 "build a false value fell through to the RemoteObject itself, a hash-table, so"
                 "(when (eval-js b \"... !== null\") ...) always ran. A JavaScript exception came"
                 "back as a RemoteObject too, and CLICK on a missing selector returned T.")
           (b:navigate browser "data:text/html,<title>values</title><button id=go onclick=\"this.textContent='clicked'\">go</button>")
           (dolist (case `(("1 === 2" nil) ("1 === 1" t) ("undefined" nil) ("null" :null)
                           ("'s'.length" 1) ("10n ** 20n" ,(expt 10 20)) ("0/0" :nan)
                           ("-1/0" :-infinity) ("[1, false, null, 'x']" #(1 nil :null "x"))
                           ("({a: 1}).a" 1)))
             (check (format nil "eval-js ~s" (first case)) (b:eval-js browser (first case)) (second case)
                    :test #'equalp))
           (check "(when (eval-js b \"document.querySelector('#nope') !== null\") :ran)"
                  (when (b:eval-js browser "document.querySelector('#nope') !== null") :ran) nil)
           (let ((err (handler-case (b:eval-js browser "throw new Error('boom')")
                        (b:browser-error (c) (princ-to-string c)))))
             (show "eval-js \"throw new Error('boom')\"" err)
             (check "a BROWSER-ERROR with the exception's text" (and (search "Error: boom" err) t) t))
           (check "click :selector \"#missing\""
                  (handler-case (b:click browser :selector "#missing")
                    (b:browser-error () :browser-error))
                  :browser-error)
           (check "click :selector \"#go\"" (b:click browser :selector "#go") t)
           (check "its onclick ran" (b:eval-js browser "document.querySelector('#go').textContent") "clicked")))

(defun demo-threads (browser)
  (section "9. Two threads on one browser (#2, round 2)"
           (para "One thread reads the websocket at a time and files each reply for the command"
                 "that waits for its id; the others wait until it files something. Two threads,"
                 "25 EVAL-JS each, on one connection:")
           (let* ((results (make-array 2 :initial-element nil))
                  (threads (loop for i below 2
                                 collect (let ((i i))
                                           (bt2:make-thread
                                            (lambda ()
                                              (setf (aref results i)
                                                    (handler-case
                                                        (loop for k below 25
                                                              count (eql (+ (* 100 i) k)
                                                                         (b:eval-js browser (format nil "~d + ~d" (* 100 i) k))))
                                                      (error (c) (princ-to-string c)))))
                                            :name (format nil "demo ~d" i))))))
             (mapc #'bt2:join-thread threads)
             (check "right answers per thread" (coerce results 'list) '(25 25)))))

(defun demo-connect (browser)
  (section "10. CONNECT-CDP: a second client on a running browser"
           (para "connect_over_cdp: CONNECT-CDP attaches its own session; its CLOSE-BROWSER detaches"
                 "and leaves the browser running.")
           (let ((other (b:connect-cdp (b:cdp-ws-url browser))))
             (check "other client: eval-js 6*7" (b:eval-js other "6*7") 42)
             (b:close-browser other)
             (check "browser still alive after the other client closed"
                    (stack-process:alive-p (b:chrome-browser-process browser)) t)
             (check "launched client still works" (b:eval-js browser "1+1") 2))))

(defun demo-close (browser)
  (section "11. CLOSE-BROWSER"
           (let ((process (b:chrome-browser-process browser))
                 (profile (b:chrome-browser-profile browser)))
             (b:close-browser browser)
             (check "process alive-p" (stack-process:alive-p process) nil)
             (check "temporary profile exists" (and (probe-file profile) t) nil))))

(defun demo-with-browser ()
  (section "12. WITH-BROWSER and *BROWSER-BACKEND* (#3)"
           (para "WITH-BROWSER binds the backend and *BROWSER-BACKEND*; the NIL-backend methods now"
                 "use *BROWSER-BACKEND* (0.1.0 ignored it).")
           (let (process)
             (b:with-browser (w)
               (setf process (b:chrome-browser-process w))
               (b:navigate nil "data:text/html,<title>with-browser</title>")
               (check "(eval-js nil \"document.title\")" (b:eval-js nil "document.title") "with-browser"))
             (check "closed on the way out" (stack-process:alive-p process) nil))))

(defparameter *form-page*
  "<title>form</title>
<label>Name <input id=name></label> <button id=save disabled>Save</button> <p id=status></p>
<div style='position:relative'><button id=hidden>Buy</button>
  <div style='position:absolute;inset:0;background:white'>cookie banner</div></div>
<script>
  const save = document.getElementById('save'), name = document.getElementById('name');
  name.addEventListener('input', () => save.disabled = false);
  save.addEventListener('click', async e => {
    console.info('saving, trusted click: ' + e.isTrusted);
    try { await fetch('http://127.0.0.1:1/save?token=secret'); }
    catch (e) { document.getElementById('status').textContent = 'offline, kept ' + name.value; }
    setTimeout(() => undefinedFunction(), 0);
  });
</script>"
  "A form that saves over the network; nothing listens there.")

(defun demo-page-tests (browser)
  (section "13. A page test: type, click, wait, read the page's log (0.5.0, #33, #39)"
    (para "INSTALLED-BROWSERS names what LAUNCH-BROWSER :BROWSER can start. TYPE-TEXT types real"
          "text, CLICK-ELEMENT is a real mouse click, WAIT-FOR takes a JavaScript expression or a"
          "function, and a page log keeps console lines, uncaught errors and requests.")
    (show "installed browsers" (mapcar #'car (b:installed-browsers)))
    (b:with-page-log (log browser)
      (b:navigate browser (html-url *form-page*))
      (b:type-text browser "Ada" :selector "#name")
      (check "typing enabled the button" (b:eval-js browser "save.disabled") nil)
      (b:click-element browser "button" :text "Save")
      (check "wait-for a JavaScript expression"
             (b:wait-for browser "document.getElementById('status').textContent" :timeout 10)
             "offline, kept Ada")
      (let ((errors (b:wait-for browser (lambda () (b:page-log-errors log)) :timeout 10)))
        (check "wait-for a function: the uncaught error"
               (and (search "undefinedFunction is not defined"
                            (b:page-error-text (first errors)))
                    t)
               t))
      (check "console.info"
             (and (find "saving, trusted click: true" (b:page-log-console log)
                        :key #'b:console-message-text :test #'equal)
                  t)
             t)
      (let ((request (find-if (lambda (r) (search "127.0.0.1:1/save" (b:network-request-url r)))
                              (b:page-log-requests log))))
        (check "the request that failed"
               (list (b:network-request-method request) (b:network-request-status request)
                     (b:network-request-error request))
               '("GET" nil "net::ERR_UNSAFE_PORT"))))
    (handler-case (progn (b:click-element browser "#hidden")
                    (check "click under the cookie banner" :clicked :refused))
      (b:browser-error (c)
        (check "click under the cookie banner" :refused :refused)
        (show "the error" c)))
    (handler-case (progn (b:wait-for browser "false" :timeout 0.5)
                    (check "wait-for what never comes" :true :timeout))
      (b:browser-timeout () (check "wait-for what never comes" :timeout :timeout)))))

(defun scripted-llm (calls)
  "A model that makes CALLS, a list of (name arguments), one per step."
  (let ((step 0))
    (llm-protocol:make-mock-llm-backend
     :handler (lambda (backend turns &key &allow-other-keys)
                (declare (ignore backend))
                (dolist (part (loop for turn in turns append (llm-protocol:llm-turn-parts turn)))
                  (when (and (llm-protocol:llm-tool-result-part-p part)
                             (equal (llm-protocol:llm-tool-result-part-id part)
                                    (format nil "call-~d" (1- step))))
                    (show (format nil "  the model reads (~:[ok~;error~])"
                                  (llm-protocol:llm-tool-result-part-error-p part))
                          (llm-protocol:llm-tool-result-part-content part))))
                (destructuring-bind (name arguments) (nth step calls)
                  (show (format nil "step ~d: ~a" (1+ step) name) arguments)
                  (prog1 (llm-protocol:make-llm-response
                          :parts (list (llm-protocol:make-llm-tool-call-part
                                        :id (format nil "call-~d" step)
                                        :name name :arguments arguments))
                          :finish-reason :tool-use)
                    (incf step)))))))

(defun demo-computer-use (browser)
  (section "14. COMPUTER-USE-LOOP: the model sees what its calls did (0.5.0, #40)"
    (para "A scripted model stands in for a real one. A bad call comes back as an error result,"
          "and the model corrects itself.")
    (b:navigate browser (html-url *form-page*))
    (let ((steps (b:computer-use-loop
                  browser
                  (scripted-llm '(("type" "{\"text\": \"Gra")
                                  ("type" "{\"text\":\"Grace\",\"selector\":\"#nme\"}")
                                  ("type" "{\"text\":\"Grace\",\"selector\":\"#name\"}")
                                  ("done" "{}")))
                  :goal "Type Grace into the name field")))
      (check "steps" (length steps) 4)
      (check "which failed"
             (loop for step in steps
                   collect (and (getf (first (b:computer-use-step-actions step)) :error) t))
             '(t t nil nil))
      (check "the field" (b:eval-js browser "document.getElementById('name').value") "Grace"))))

(defun demo-lost-browser ()
  (section "15. A browser that goes away says so (0.5.0, #36, #38, #45)"
    (para "The browser process is killed under the client. BROWSER-DISCONNECTED has the exit"
          "code and the end of the browser's own log; log-protocol gets one line.")
    (let* ((lines (make-string-output-stream))
           (before log-protocol:*log-backend*)
           (browser nil))
      (setf log-protocol:*log-backend*
            (log-protocol:make-stream-log-backend :stream lines))
      (unwind-protect
           (progn
             (setf browser (b:launch-browser))
             (stack-process:kill (b:chrome-browser-process browser) :force t)
             (handler-case (progn (b:eval-js browser "1")
                             (check "eval-js" :answered :disconnected))
               (b:browser-disconnected (c)
                 (check "process status" (b:browser-disconnected-process-status c) :exited)
                 (show "exit code" (b:browser-disconnected-exit-code c))
                 (check "the browser's log is there"
                        (and (search "DevTools listening" (b:browser-error-log-tail c)) t) t))))
        (when browser (b:close-browser browser))
        (setf log-protocol:*log-backend* before))
      (let ((log (get-output-stream-string lines)))
        (check "log lines"
               (loop for text in '("browser started" "browser connection lost" "browser stopped")
                     collect (and (search text log) t))
               '(t t t))))
    (handler-case (progn (b:launch-browser :browser :no-such-browser)
                    (check "a browser that is not installed" :started :error))
      (b:browser-error (c) (show "launch-browser :browser :no-such-browser" c)))))

(defun run-demos ()
  "Run every section. → T when every check matched and no section failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (demo-chrome-json)
  (cond
   ((null (b:find-browser-executable))
    (format t "~&~%No Chrome / Chromium / Edge found (set CHROME_PATH): sections 2-12 skipped.~%")
    (push "no browser" *failed-sections*))
   (t
    (let ((browser (b:launch-browser)))
      (unwind-protect
          (progn
            (demo-launch browser)
            (demo-replies-by-id browser)
            (demo-navigate browser)
            (demo-navigate-own-document browser)
            (demo-events browser)
            (demo-octets browser)
            (demo-print-pdf browser)
            (demo-route browser)
            (demo-js-values browser)
            (demo-threads browser)
            (demo-connect browser)
            (demo-page-tests browser)
            (demo-computer-use browser)
            (demo-close browser))
        (b:close-browser browser)))
    (demo-with-browser)
    (demo-lost-browser)))
  (format t "~&~%~d checks, ~d mismatched~@[; failed sections: ~{~a~^, ~}~]~%"
          *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
