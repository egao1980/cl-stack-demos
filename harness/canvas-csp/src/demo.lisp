(in-package #:harness-demos-canvas-csp)

;;; canvas-protocol 0.7.0 (canvas-protocol#8): <style> elements and CSP Level 3
;;; style-src in CSP-VIOLATIONS and PAGE, each verdict checked against
;;; headless Chrome.

(defparameter +engine-css+
  "path,rect{stroke:currentColor} g.placeholder{visibility:hidden}"
  "The rules engine SVG (Verovio) ships in its own <style>: without them the
staff lines have no stroke and placeholders show.")

(defparameter +nonce+ "q8Zb1VpYlR3wNw"
  "A fixed nonce so the output is the same on every run (a server makes a new
one per response).")

(defun node (tag attributes &rest children)
  (stack-html:make-html-element
   tag :attributes attributes
       :children (mapcar (lambda (c)
                           (if (stringp c) (make-instance 'stack-html:html-text :data c) c))
                         children)))

(defun engine-svg (&key nonce (css +engine-css+))
  "A stand-in for engine output: a <style> the drawing depends on."
  (node "svg" '(("viewBox" . "0 0 120 40") ("width" . "120") ("height" . "40"))
        (node "style" (and nonce (list (cons "nonce" nonce))) css)
        (node "g" '(("class" . "staff"))
              (node "path" '(("d" . "M0 10 H120 M0 20 H120 M0 30 H120")
                            ("stroke-width" . "1"))))
        (node "g" '(("class" . "placeholder"))
              (node "rect" '(("x" . "50") ("y" . "5") ("width" . "10") ("height" . "30"))))))

(defun sha256-source (text)
  "The CSP hash source expression of TEXT."
  (format nil "'sha256-~A'"
          (stack-encoding:encode
           (stack-crypto:digest (stack-encoding:encode-to-octets text :encoding :utf-8)
                                :algorithm :sha256
                                :backend (crypto-backend-ironclad:make-ironclad-crypto-backend))
           :encoding :base64)))

(defun header (n title)
  (format t "~&~%== ~D. ~A~%" n title))

(defun show-violations (violations)
  (if violations
      (dolist (v violations)
        (format t "   ~S~%" v))
      (format t "   NIL (clean)~%")))

(defmacro with-resolver (() &body body)
  `(let ((canvas:*canvas-resolver*
           (canvas:make-path-resolver :prefix "/canvas/" :asset-prefix "/canvas-assets/")))
     ,@body))

(defun body-html (document)
  "The <body> of a rendered PAGE."
  (let* ((html (canvas:to-html document))
         (start (search "<body>" html))
         (end (search "</body>" html)))
    (subseq html (+ start 6) end)))

;;; Chrome: each case's tree in a page under its policy, the first
;;; securitypolicyviolation per element collected before the policy applies.

(defparameter +collector+
  "window.__v=[];window.__seen=new WeakSet();document.addEventListener('securitypolicyviolation',function(e){var t=e.target;if(t&&t.nodeType===1){if(window.__seen.has(t))return;window.__seen.add(t);}window.__v.push([t.localName,e.effectiveDirective]);},true);")

(defun chrome-page (policy tree)
  (format nil "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><script>~A</script>~{<meta http-equiv=\"Content-Security-Policy\" content=\"~A\">~}</head><body>~A</body></html>"
          +collector+
          (mapcar (lambda (p) (string-trim " " p)) (uiop:split-string policy :separator ","))
          (canvas:to-html tree)))

(defun chrome-violations (browser file policy tree)
  (with-open-file (out file :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string (chrome-page policy tree) out))
  (stack-browser:navigate browser (format nil "file://~A" (namestring file)))
  (loop for row across (stack-browser:eval-js
                        browser "new Promise(function(r){setTimeout(function(){r(window.__v)},200)})")
        collect (list (aref row 0) (aref row 1))))

(defun canvas-verdict (policy tree)
  "CSP-VIOLATIONS in Chrome's terms: (element directive)."
  (loop for v in (canvas:csp-violations tree :policy policy)
        collect (list (getf v :element)
                      (ecase (getf v :kind)
                        (:inline-style-element "style-src-elem")
                        (:inline-style "style-src-attr")))))

(defun run-demos ()
  (let ((cases '()))
    (flet ((record (label policy tree)
             (push (list label policy tree) cases)
             (let ((v (canvas:csp-violations tree :policy policy)))
               (format t "~&   ~A~%   policy ~S~%" label policy)
               (show-violations v))))

      (header 1 "csp-violations sees the engine's <style> (canvas:+canvas-csp+)")
      (format t "   +canvas-csp+ = ~S~%" canvas:+canvas-csp+)
      (show-violations (canvas:csp-violations (engine-svg)))
      (record "engine SVG, default policy" canvas:+canvas-csp+ (engine-svg))

      (header 2 "page refuses it: canvas-csp-error, restart strip-violations")
      (with-resolver ()
        (handler-case (canvas:page (engine-svg) :htmx nil)
          (canvas:canvas-csp-error (c)
            (format t "   ~A: ~A~%" (type-of c) c)
            (show-violations (canvas:csp-error-violations c))))
        (let ((doc (handler-bind ((canvas:canvas-csp-error
                                    (lambda (c)
                                      (format t "   restarts: ~{~(~A~)~^, ~}~%"
                                              (mapcar #'restart-name (compute-restarts c)))
                                      (invoke-restart 'canvas:strip-violations))))
                     (canvas:page (engine-svg) :htmx nil))))
          (format t "   after strip-violations, the body is:~%   ~A~%" (body-html doc))
          (format t "   (the <style> is gone, so a browser would draw no staff lines)~%")))

      (header 3 "a nonce in the server's policy lets it through (page :csp)")
      (let ((policy (format nil "default-src 'self'; style-src 'self' 'nonce-~A'" +nonce+)))
        (record "engine SVG with nonce" policy (engine-svg :nonce +nonce+))
        (with-resolver ()
          (let ((doc (canvas:page (engine-svg :nonce +nonce+) :htmx nil :csp policy)))
            (format t "   page :csp -> body keeps <style nonce>: ~A~%"
                    (and (search "<style nonce=" (body-html doc)) t))))
        (record "engine SVG without the nonce" policy (engine-svg))
        (record "engine SVG, wrong nonce" policy (engine-svg :nonce "not-it")))

      (header 4 "or a sha256 hash of the CSS")
      (let ((policy (format nil "style-src 'self' ~A" (sha256-source +engine-css+))))
        (record "engine SVG, hashed CSS" policy (engine-svg))
        (record "engine SVG, CSS changed by one space" policy
                (engine-svg :css (concatenate 'string +engine-css+ " "))))

      (header 5 "CSP Level 3 details")
      (record "'unsafe-inline' is ignored next to a nonce"
              (format nil "style-src 'nonce-~A' 'unsafe-inline'" +nonce+) (engine-svg))
      (record "'unsafe-inline' alone allows it" "style-src 'self' 'unsafe-inline'" (engine-svg))
      (let ((p (node "p" '(("style" . "color:red")) "x")))
        (record "a hashed style attribute without 'unsafe-hashes'"
                (format nil "style-src ~A" (sha256-source "color:red")) p)
        (record "with 'unsafe-hashes'"
                (format nil "style-src 'unsafe-hashes' ~A" (sha256-source "color:red")) p))
      (record "style-src-elem allows elements, style-src-attr falls back to style-src"
              "style-src-elem 'unsafe-inline'; style-src 'self'"
              (list (engine-svg) (node "p" '(("style" . "color:red")) "x")))
      (record "two policies: both must allow" "style-src 'unsafe-inline', style-src 'self'"
              (engine-svg)))

    (header 6 "the same cases in headless Chrome")
    (handler-case
        (let ((file (merge-pathnames (format nil "canvas-csp-~D.html" (random 1000000 (make-random-state t)))
                                     (uiop:temporary-directory)))
              (agree 0))
          (unwind-protect
               (stack-browser:with-browser (b)
                 (loop for (label policy tree) in (reverse cases)
                       for chrome = (chrome-violations b file policy tree)
                       for ours = (canvas-verdict policy tree)
                       do (when (equal chrome ours) (incf agree))
                          (format t "   ~:[DIFFER~;agree ~] ~A: ~S~%"
                                  (equal chrome ours) label chrome)))
            (when (probe-file file) (delete-file file)))
          (format t "   ~D of ~D cases agree with Chrome~%" agree (length cases)))
      (stack-browser:browser-error (e)
        (format t "   skipped: no browser (~A)~%" e)))
    (header 7 "0.8.0: el refuses <style> at construction; *canvas-csp* lets a nonced one through")
    (handler-case (canvas:el :style nil +engine-css+)
      (canvas:canvas-csp-error (c)
        (format t "   (el :style nil css) -> ~A: ~A~%" (type-of c) c)
        (show-violations (canvas:csp-error-violations c))))
    (let ((canvas:*canvas-csp* (format nil "style-src 'self' 'nonce-~A'" +nonce+)))
      (format t "   *canvas-csp* = ~S~%" canvas:*canvas-csp*)
      (let ((style (canvas:el :style (list :nonce +nonce+) +engine-css+)))
        (format t "   (el :style '(:nonce ...) css) -> ~A~%" (canvas:to-html style))
        (format t "   csp-violations, default policy = *canvas-csp*: ~S~%"
                (canvas:csp-violations style))
        (with-resolver ()
          (format t "   page, default :csp = *canvas-csp*, keeps it: ~A~%"
                  (and (search "<style nonce=" (body-html (canvas:page style :htmx nil))) t))))
      (handler-case (canvas:el :style (list :nonce "not-it") +engine-css+)
        (canvas:canvas-csp-error (c)
          (format t "   wrong nonce -> ~A~%" c))))
    (values)))
