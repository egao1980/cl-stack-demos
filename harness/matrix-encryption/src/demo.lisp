(defpackage #:harness-demos-matrix-encryption
  (:use #:cl #:cl-stack-vodozemac)
  (:import-from #:encoding-protocol #:decode-utf-8-strict)
  (:export #:run-demos))

(in-package #:harness-demos-matrix-encryption)

;;; A homeserver sees what is in *SERVER* and what SAY-ON-WIRE prints, and nothing else.

(defvar *server* nil
  "What the devices have uploaded: a hash table of name to plist.")

(defvar *failures* 0)

(defun section (title)
  (format t "~&~%== ~A~%" title))

(defun check (what true)
  (format t "  ~:[FAILED~;ok~]  ~A~%" true what)
  (unless true (incf *failures*)))

(defun text (octets)
  (decode-utf-8-strict octets))

;;; --- keys

(defun upload-keys (name account)
  "Publish the identity of ACCOUNT and five signed one-time keys. (Matrix signs a JSON
object with the key in it; here it is the key alone.)"
  (generate-one-time-keys account 5)
  (setf (gethash name *server*)
        (list :identity (account-curve25519-key account)
              :fingerprint (account-ed25519-key account)
              :one-time (loop for (nil . key) in (account-one-time-keys account)
                              collect (cons key (account-sign account key)))))
  (mark-keys-as-published account)
  (format t "  ~A uploads an identity key and 5 signed one-time keys~%" name))

(defun claim-key (name)
  "One verified one-time key of the device NAME, which nobody else gets."
  (let ((device (gethash name *server*)))
    (destructuring-bind (key . signature) (pop (getf device :one-time))
      (setf (gethash name *server*) device)
      (ed25519-verify (getf device :fingerprint) key signature)
      key)))

(defun open-channel (account name)
  "An Olm session from ACCOUNT to the device NAME."
  (create-outbound-session account (getf (gethash name *server*) :identity) (claim-key name)))

(defun share-room-key (sender-account sender room name receiver-account)
  "Send the key of the group session ROOM to the device NAME over Olm. Returns the
receiver's end of ROOM."
  (with-wiped-octets ((room-key (group-session-key room)))
    (with-handles ((channel (open-channel sender-account name)))
      (multiple-value-bind (type body) (olm-encrypt channel room-key)
        (format t "  ~A -> ~A: the room key, in an Olm message of type ~D and ~D characters~%"
                sender name type (length body))
        (with-handles (((inbound received)
                        (create-inbound-session receiver-account
                                                (getf (gethash sender *server*) :identity) body)))
          (with-wiped-octets ((received received))
            (make-inbound-group-session received)))))))

;;; --- the room

(defun read-room (name session messages)
  "The texts of MESSAGES as the device NAME sees them, which are printed. One it cannot
decrypt is replaced by a placeholder, through the restart USE-VALUE."
  (format t "  ~A reads:~%" name)
  (loop for message in messages
        for plaintext = (handler-bind
                            ((vodozemac-decryption-error
                               (lambda (condition)
                                 (format t "    ~(~A~), ~S~%      ~A~%      restart: use-value~%"
                                         (type-of condition) (vodozemac-error-code condition)
                                         condition)
                                 (use-value nil condition))))
                          (group-decrypt session message))
        for shown = (and plaintext (text plaintext))
        do (format t "    ~:[[unable to decrypt]~;~:*~A~]~%" shown)
        collect shown))

(defun refused (function)
  "The code of the VODOZEMAC-ERROR that FUNCTION signals, which is printed."
  (handler-case (progn (funcall function) nil)
    (vodozemac-error (condition)
      (format t "    ~(~A~): ~A~%" (type-of condition) condition)
      (vodozemac-error-code condition))))

(defun changed (text index)
  (let ((copy (copy-seq text)))
    (setf (char copy index) (if (char= #\A (char copy index)) #\B #\A))
    copy))

(defun show-room (alice bob carol)
  (with-handles ((room (make-group-session))
                 (bob-room (share-room-key alice "alice" room "bob" bob)))
    (let ((messages (loop for line in '("Lunch at noon?" "The usual place.")
                          collect (group-encrypt room line))))
      (format t "  the server stores: ~A...~%" (subseq (first messages) 0 12))
      (section "Carol joins later")
      (with-handles ((carol-room (share-room-key alice "alice" room "carol" carol)))
        (setf messages (append messages (list (group-encrypt room "Carol is coming too ✓"))))
        (check "Bob reads all three"
               (equal '("Lunch at noon?" "The usual place." "Carol is coming too ✓")
                      (read-room "bob" bob-room messages)))
        (check "Carol reads only the third"
               (equal '(nil nil "Carol is coming too ✓")
                      (read-room "carol" carol-room messages))))
      (section "A server that meddles")
      (check "a changed message is refused, and the next one still read"
             (equal '(nil "The usual place.")
                    (read-room "bob" bob-room
                               (list (changed (third messages) 30) (second messages)))))
      (check "the same message again has the same index, which gives a replay away"
             (= 0 (nth-value 1 (group-decrypt bob-room (first messages)))
                (nth-value 1 (group-decrypt bob-room (first messages)))))
      (let ((device (gethash "bob" *server*)))
        ;; The server puts a key of its own in place of Bob's.
        (setf (car (first (getf device :one-time)))
              (curve25519-public-key (generate-curve25519-secret))
              (gethash "bob" *server*) device)
        (check "a one-time key that Bob did not sign is refused"
               (eq :signature (refused (lambda () (open-channel alice "bob")))))))))

;;; --- verification and storage

(defun show-verification ()
  (let ((alice (make-sas))
        (bob (make-sas))
        (info "MATRIX_KEY_VERIFICATION_SAS|alice|bob|demo"))
    (let ((alice-key (sas-public-key alice))
          (bob-key (sas-public-key bob)))
      (with-handles ((alice (establish-sas alice bob-key))
                     (bob (establish-sas bob alice-key)))
        (check "both screens show the same three numbers"
               (equal (sas-decimals alice info) (sas-decimals bob info)))
        (check "and the same seven emoji"
               (equal (sas-emoji-indices alice info) (sas-emoji-indices bob info)))
        (check "the MAC of Bob's device key holds"
               (verify-sas-mac alice "bob's key" "MAC|bob" (sas-mac bob "bob's key" "MAC|bob")))
        (check "the MAC of another key does not"
               (refused (lambda ()
                          (verify-sas-mac alice "mallory's key" "MAC|bob"
                                          (sas-mac bob "bob's key" "MAC|bob")))))))))

(defun show-restart (bob)
  (with-wiped-octets ((key (generate-curve25519-secret)) ; 32 random octets
                      (other-key (generate-curve25519-secret)))
    (let ((stored (pickle bob key)))
      (format t "  on disk: ~D characters~%" (length stored))
      (with-handles ((again (unpickle :account stored key)))
        (check "the account is the same after a restart"
               (equal (account-ed25519-key bob) (account-ed25519-key again))))
      (check "another storage key does not open it"
             (refused (lambda () (unpickle :account stored other-key)))))))

(defun run-demos ()
  "Run every section. Signals an error when a check failed."
  (let ((*server* (make-hash-table :test #'equal))
        (*failures* 0))
    (format t "cl-stack-vodozemac ~A, vodozemac ~A~%"
            (asdf:component-version (asdf:find-system "cl-stack-vodozemac"))
            (vodozemac-version))
    (with-handles ((alice (make-account))
                   (bob (make-account))
                   (carol (make-account)))
      (section "Three devices publish their keys")
      (upload-keys "alice" alice)
      (upload-keys "bob" bob)
      (upload-keys "carol" carol)
      (section "Alice opens an encrypted room with Bob")
      (show-room alice bob carol)
      (section "Alice and Bob compare what they see")
      (show-verification)
      (section "Bob's device restarts")
      (show-restart bob))
    (format t "~&~%~:[~D check~:P failed~;all checks passed~]~%" (zerop *failures*) *failures*)
    (when (plusp *failures*)
      (error "~D check~:P failed" *failures*))))
