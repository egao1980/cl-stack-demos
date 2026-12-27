(defpackage #:harness-demos-ip-global
  (:use #:cl)
  (:local-nicknames (#:ip #:ip-protocol))
  (:export #:run-demos))

(in-package #:harness-demos-ip-global)

;;; A service fetches a URL a user gave it. The host must not be a machine of
;;; the service's own network: that is server-side request forgery (SSRF).

(defparameter *private-ipv4*
  (mapcar #'ip:parse-network '("10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16" "127.0.0.0/8"
                               "169.254.0.0/16"))
  "The list people write by hand.")

(defun hand-written-guard (address)
  "True when ADDRESS is in none of *PRIVATE-IPV4*."
  (notany (lambda (network) (ip:ip-contains-p network address)) *private-ipv4*))

(defparameter *addresses*
  '(("93.184.216.34" t "a public web server")
    ("2606:4700:4700::1111" t "a public resolver, IPv6")
    ("10.0.0.5" nil "private")
    ("169.254.169.254" nil "cloud metadata")
    ("::1" nil "loopback, IPv6")
    ("fd00::5" nil "unique local, IPv6")
    ("100.64.0.1" nil "carrier NAT")
    ("0.0.0.0" nil "this host")
    ("::ffff:169.254.169.254" nil "metadata, IPv4-mapped")
    ("64:ff9b::a9fe:a9fe" nil "metadata behind NAT64")
    ("64:ff9b::5db8:d822" t "the public web server behind NAT64")
    ("2002:a00:5::1" nil "10.0.0.5 in 6to4")
    ("2001:0:a00:5::1" nil "Teredo")
    ("::10.0.0.5" nil "IPv4-compatible")
    ("224.0.0.1" nil "multicast"))
  "(address global-p what).")

(defun run-demos ()
  "→ T when IP-GLOBAL-P answers as expected for every address."
  (let ((ok t) (missed 0))
    (format t "~&May the service connect to it?~2%  ~26a ~10a ~a~%"
            "address" "own list" "ip-global-p")
    (loop for (text expected what) in *addresses*
          for address = (ip:parse-ip text)
          for own = (and (hand-written-guard address) t)
          for global = (and (ip:ip-global-p address) t)
          do (unless (eq global expected) (setf ok nil))
             (when (and own (not expected)) (incf missed))
             (format t "  ~26a ~10a ~14a ~a~%" text (if own "yes" "no") (if global "yes" "no") what))
    (format t "~%The hand-written list lets ~d addresses through that are not public.~%" missed)
    (format t "ip-global-p: ~:[MISMATCH~;all as expected~]~%" ok)
    ok))
