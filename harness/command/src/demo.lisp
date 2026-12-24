(in-package #:harness-demos-command)

;;; The model: a small item list. The commands' functions change it.

(defvar *items* nil "Alist of id and name.")

(defun reset-items ()
  (setf *items* (list (cons 1 "Milk") (cons 2 "Bread") (cons 3 "Eggs"))))

(defun rename-item! (context &key item name)
  (declare (ignore context))
  (setf (cdr (assoc item *items*)) name)
  (list :renamed item name))

(defun delete-item! (context &key item)
  (declare (ignore context))
  (setf *items* (remove item *items* :key #'car))
  (list :deleted item))

(defun search-items! (context &key query limit mode)
  (declare (ignore context))
  (let ((hits (remove-if-not (lambda (name)
                               (if (eq mode :exact)
                                   (string-equal name query)
                                   (search query name :test #'char-equal)))
                             (mapcar #'cdr *items*))))
    (subseq hits 0 (min limit (length hits)))))

;;; One declaration per operation.

(define-command-group view () (:label "View") (:order 10))
(define-command-group edit (view) (:label "Edit") (:order 20))

(define-command rename-item
    ((item integer :description "The item to rename")
     (name string :min-length 1 :description "The new name"))
  (:documentation "Rename an item")
  (:groups edit)
  (:shortcut "F2")
  (:enabled-when (policy can-edit))
  (:function rename-item!))

(define-command delete-item
    ((item integer :description "The item to delete"))
  (:documentation "Delete an item")
  (:groups edit)
  (:effect :destructive)
  (:shortcut "Delete")
  (:enabled-when (policy can-edit))
  (:function delete-item!))

(define-command move-item
    ((item integer) (position (integer 0)))
  (:documentation "Move an item; the program handles this one as a message")
  (:groups edit)
  (:enabled-when (policy can-edit)))

(define-command search-items
    ((query string :min-length 1)
     (limit (integer 1 100) :default 20)
     (mode (member :fuzzy :exact) :optional t))
  (:name "search")
  (:documentation "Search the list")
  (:groups view)
  (:effect :read)
  (:shortcut "Ctrl+F")
  (:function search-items!))

;;; The one rule that enables and disables the editing commands.

(defpolicy can-edit ()
  (forbid :id "read-only" :when (mode "read-only")
          :feedback "The list is read-only")
  (forbid :id "nothing-selected" :action "*-item" :when (not (>= (selected-count) 1))
          :feedback "Select an item first")
  (ask :id "confirm-delete" :when (effect "destructive")
       :feedback "Deleting cannot be undone")
  (permit :id "editing" :when (mode "edit")))

(defparameter *contexts*
  (list (cons "editing, one selected"
              (make-command-context :facts '((mode "edit") (selected-count 1))))
        (cons "editing, none selected"
              (make-command-context :facts '((mode "edit") (selected-count 0))))
        (cons "read-only"
              (make-command-context :facts '((mode "read-only") (selected-count 1))))))

(defun context (label) (cdr (assoc label *contexts* :test #'string=)))

(defun banner (title) (format t "~%== ~A ==~%" title))

(defun indent (text)
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (format t "    ~A~%" line))))

(defun section-declare ()
  (banner "1. One declaration per operation")
  (format t "~12A ~14A ~12A ~8A ~8A ~7A ~A~%"
          "external" "label" "effect" "groups" "shortcut" "offline" "arguments")
  (dolist (c (group-commands 'edit))
    (format t "~12A ~14A ~12A ~(~8A~) ~8A ~(~7A~) ~{~A~^, ~}~%"
            (command-external-name c) (command-label c) (command-effect c)
            (command-groups c) (or (command-shortcut c) "-") (command-offline c)
            (mapcar (lambda (a)
                      (format nil "~(~A~)~:[~;?~]" (argument-name a) (argument-optional-p a)))
                    (command-arguments c))))
  (format t "group EDIT includes VIEW: its own commands first, then VIEW's.~%")
  (format t "find by external name: ~S -> ~S~%"
          "search" (command-name (find-command "search")))
  (format t "an argument's schema: ~S, default ~S~%"
          (argument-schema (second (command-arguments (find-command 'search-items))))
          (argument-default (second (command-arguments (find-command 'search-items))))))

(defun section-availability ()
  (banner "2. Enabled and disabled by one rule")
  (dolist (entry *contexts*)
    (format t "~A:~%" (car entry))
    (dolist (c (all-commands))
      (multiple-value-bind (effect reason) (command-availability (command-name c) (cdr entry))
        (format t "  ~12A ~7A ~@[~A~]~%" (command-external-name c) effect reason))))
  (format t "~%Why is rename-item greyed out when the list is read-only? The policy's own text:~%")
  (indent (explain-availability 'rename-item (context "read-only")))
  (format t "An argument is a fact too: (argument \"item\" 2) reaches the policy with~%  ~S~%"
          '(delete-item :item 2))
  (format t "  -> ~A~%" (command-availability '(delete-item :item 2) (context "editing, one selected")))
  (format t "The facts rename-item's rule reads (ask again only when one changes): ~S~%"
          (command-dependencies (find-command 'rename-item)))
  (format t "A palette for \"editing, none selected\" (forbidden ones left out): ~{~A~^, ~}~%"
          (mapcar #'command-external-name
                  (available-commands (context "editing, none selected") :groups '(edit))))
  (format t "The same, read commands only: ~{~A~^, ~}~%"
          (mapcar #'command-external-name
                  (available-commands (context "editing, one selected") :groups '(edit) :effect :read))))

(defun section-text ()
  (banner "3. A command line, parsed and unparsed")
  (dolist (line '("rename-item 2 \"Rye bread\""
                  "rename-item :name \"Rye bread\" :item \"2\""
                  "(search bread :mode exact)"
                  "SEARCH eggs 5"
                  "rename-item 2"
                  "delete-item"))
    (let ((invocation (parse-invocation line)))
      (format t "~38S -> ~S~%~38@T    ~:[pending~;complete~], unparsed: ~A~%"
              line invocation (complete-p invocation) (unparse-invocation invocation))))
  (format t "Lines that are refused:~%")
  (dolist (line '("rename-item 2 \"a\" \"b\"" "rename-item #.(delete-file \"x\")"
                  "frobnicate 1" "rename-item :colour red" "rename-item two"))
    (handler-case (format t "  ~34S -> ~S~%" line (parse-invocation line))
      (command-error (c)
        (format t "  ~34S -> ~A: ~A~%" line (type-of c) c)))))

(defun section-pending ()
  (banner "4. A pending invocation, filled argument by argument")
  (let ((invocation (parse-invocation "rename-item"))
        (answers '("two" "2" "" "Rye bread")))
    (format t "start: ~S~%" invocation)
    (loop for argument = (next-argument invocation)
          while argument
          do (let ((answer (pop answers)))
               (format t "  wants ~(~A~) (~A): ~S " (argument-name argument)
                       (argument-documentation argument) answer)
               (if (fits-argument-p (invocation-command invocation) (argument-name argument)
                                    answer :coerce t)
                   (progn
                     (setf invocation (supply-argument invocation (argument-name argument)
                                                       answer :coerce t))
                     (format t "fits -> ~S~%" invocation))
                   (format t "does not fit, ask again~%"))))
    (format t "complete: ~S; the value is plain data, any view or agent could have supplied each step.~%"
            (complete-p invocation))
    invocation))

(defun run-with (label invocation context handler)
  "Run INVOCATION; HANDLER sees every command-error first and may invoke a restart."
  (format t "  ~A~%" label)
  (handler-case
      (handler-bind ((command-error handler))
        (format t "    => ~S~%" (run-command invocation context :coerce t)))
    (command-error (c)
      (format t "    => ~A: ~A~%" (type-of c) c))))

(defun say (c) (format t "    signalled ~A: ~A~%" (type-of c) c))

(defun section-run (invocation)
  (banner "5. Running, with conditions and restarts")
  (reset-items)
  (let ((editing (context "editing, one selected")))
    (run-with "a complete invocation" invocation editing #'say)
    (run-with "defaults reach the function" '(search-items :query "e") editing #'say)
    (run-with "incomplete; the handler supplies the rest (SUPPLY-ARGUMENTS)"
              '(rename-item :item 1) editing
              (lambda (c)
                (say c)
                (when (typep c 'command-incomplete)
                  (format t "    missing: ~{~(~A~)~^, ~}~%"
                          (mapcar #'argument-name (command-error-missing c)))
                  (invoke-restart 'supply-arguments '(:name "Oat milk")))))
    (run-with "a bad value; the handler gives another (USE-VALUE, checked again)"
              '(rename-item :item "one" :name "Whole milk") editing
              (lambda (c)
                (say c)
                (when (typep c 'invalid-argument) (use-value 1 c))))
    (run-with "destructive: the policy asks; the handler approves (APPROVE)"
              '(delete-item :item 3) editing
              (lambda (c)
                (say c)
                (when (typep c 'command-needs-approval)
                  (format t "    reason: ~A~%" (command-error-reason c))
                  (invoke-restart 'approve))))
    (run-with "destructive: the handler denies (DENY)"
              '(delete-item :item 2) editing
              (lambda (c)
                (when (typep c 'command-needs-approval)
                  (say c)
                  (invoke-restart 'deny))))
    (run-with "forbidden by the rule: no restart, the reason is in the condition"
              '(rename-item :item 2 :name "Toast") (context "read-only") #'say)
    (run-with "no function: the program was meant to handle the message itself"
              '(move-item :item 2 :position 0) editing #'say)
    (format t "the list now: ~S~%" *items*)))

(defun section-dynamic ()
  (banner "6. Declarations are data: a command added and removed at run time")
  (let ((before (registry-generation)))
    (ensure-command 'archive-item
                    :arguments '((item integer) (count (integer 1) :default 1))
                    :groups '(edit)
                    :enabled-when '(policy can-edit)
                    :function (lambda (context &key item count)
                                (declare (ignore context))
                                (list :archived item :copies count)))
    (format t "added archive-item (an argument named COUNT defines no function: ~A)~%"
            (if (eq (symbol-function 'count) #'cl:count) "CL:COUNT untouched" "clobbered"))
    (format t "generation ~A -> ~A; the edit group now holds: ~{~A~^, ~}~%"
            before (registry-generation)
            (mapcar #'command-external-name (group-commands 'edit)))
    (format t "run from text: ~S~%"
            (run-command (parse-invocation "archive-item 2")
                         (context "editing, one selected")))
    (handler-case (ensure-command 'broken :arguments '((a integer) (a string)))
      (invalid-command-declaration (c)
        (format t "a refused declaration: ~A~%" c)))
    (remove-command 'archive-item)
    (format t "removed; generation ~A; find-command now: ~S~%"
            (registry-generation) (find-command 'archive-item :errorp nil))))

(defun run-demos ()
  (let ((*package* (find-package '#:harness-demos-command))
        (*print-pretty* nil))
    (reset-items)
    (section-declare)
    (section-availability)
    (section-text)
    (let ((invocation (section-pending)))
      (section-run invocation))
    (section-dynamic)
    (format t "~%done~%"))
  (values))
