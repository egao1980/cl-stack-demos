(in-package #:harness-demos-decisions)

(defparameter *ticket*
  "The parcel arrived crushed and the customer is angry.")

;;; Hand-written: (ticket . is the item damaged?)
(defparameter *labelled*
  '(("The screen has a long crack across it." . t)
    ("Works perfectly, thank you for the quick delivery." . nil)
    ("One leg of the chair was snapped off in the box." . t)
    ("I would like to change my delivery address." . nil)
    ("The mug was in pieces when I opened the parcel." . t)
    ("The colour is darker than in the photo." . nil)
    ("Water got into the package and the book is warped." . t)
    ("Please send me an invoice for last month." . nil)
    ("The zipper broke off the first time I used it." . t)
    ("The parcel has not arrived yet." . nil)
    ("There is a deep dent in the side of the kettle." . t)
    ("The box was dented but the lamp inside is fine." . nil)
    ("The glass door is shattered." . t)
    ("I ordered two and received three." . nil)
    ("The keyboard is missing two keys that fell off." . t)
    ("How do I pair the headphones with my phone?" . nil)
    ("The fabric is torn along the seam." . t)
    ("The manual is in German, can I get an English one?" . nil)
    ("The battery cover is cracked and will not close." . t)
    ("I am very happy with the new table." . nil)
    ("The handle came bent and will not turn." . t)
    ("I was charged twice for one order." . nil)
    ("The vase has a chip on the rim." . t)
    ("The size is too small, I want to exchange it." . nil)))

(defun banner (title)
  (format t "~&~%== ~a~%" title))

(defun answers (backend state &rest questions)
  (dec:decision-result-answers
   (dec:decide backend (list :state state :questions questions))))

(defun mass (answer)
  (dec:distribution-mass (dec:decision-answer-distribution answer)))

(defun yes (answer)
  (cdr (assoc :true (mass answer))))

(defun show-answer (answer)
  (let ((id (dec:question-id (dec:decision-answer-question answer))))
    (typecase answer
      (dec:refused-answer (format t "  ~(~a~): refused~%" id))
      (dec:box-answer
       (format t "  ~(~a~): box ~{~a~^ ~} in a 640x480 image, confidence ~,2f~%" id
               (multiple-value-list
                (dec:box-region-pixels (dec:box-answer-region answer) 640 480))
               (dec:answer-confidence answer)))
      (t (format t "  ~(~a~): ~{~a~^  ~}~@[  score ~,2f~]  confidence ~,2f~%" id
                 (loop for (key . p) in (mass answer)
                       collect (format nil "~(~a~) ~,3f" key p))
                 (dec:decision-answer-score answer)
                 (dec:answer-confidence answer))))))

;;; 1-3: a real model

(defun section-live (backend)
  (banner "1. Three typed questions in one request")
  (format t "  ticket: ~a~%" *ticket*)
  (let ((result (dec:decide
                 backend
                 (list :state *ticket*
                       :questions
                       '((:type :noul :id :damaged :instructions "Is the item damaged?")
                         (:type :choice :id :route :instructions "What should support do?"
                          :criteria (:refund "Send the money back"
                                     :nothing "No action is needed"))
                         (:type :score :id :mood :instructions "How upset is the customer?"
                          :criteria ("calm" "annoyed" "furious")))))))
    (mapc #'show-answer (dec:decision-result-answers result))
    (format t "  model ~a, ~d input tokens~%"
            (dec:decision-result-model result)
            (dec:decision-usage-input-tokens (dec:decision-result-usage result)))))

(defun ask-all (backend)
  "For each labelled ticket: (yes-p, yes-p of the negation), one request each."
  (loop for (ticket) in *labelled*
        collect (list (yes (first (answers backend ticket
                                           '(:type :noul :id :q
                                             :instructions "The item is damaged."))))
                      (yes (first (answers backend ticket
                                           '(:type :noul :id :q
                                             :instructions "The item is not damaged.")))))))

(defun section-label-free (backend asked)
  (banner "2. Checks that need no labels")
  (multiple-value-bind (mean max) (ev:coherence-gap asked)
    (format t "  P(damaged) + P(not damaged) misses 1 by ~,3f on average, ~,3f at worst (~d tickets)~%"
            mean max (length asked)))
  (let ((questions '((:type :noul :id :damaged :instructions "The item is damaged.")
                     (:type :noul :id :late :instructions "The delivery is late.")
                     (:type :choice :id :route :instructions "What should support do?"
                      :criteria (:refund "Send the money back"
                                 :answer "Answer a question"
                                 :nothing "No action is needed")))))
    (flet ((record (ticket answers)
             (loop for answer in answers
                   collect (list :id (list ticket (dec:question-id
                                                   (dec:decision-answer-question answer)))
                                 :mass (mass answer)))))
      (let ((packed (loop for (ticket) in *labelled*
                          append (record ticket (apply #'answers backend ticket questions))))
            (separate (loop for (ticket) in *labelled*
                            append (loop for question in questions
                                         append (record ticket
                                                        (answers backend ticket question))))))
        (format t "  bundled against one by one: ~,1f % of ~d winners flip, largest shift ~,3f~%"
                (* 100 (ev:decision-flip-rate (list :answers packed) (list :answers separate)))
                (length packed)
                (ev:isolation-delta (list :answers packed) (list :answers separate)))))))

(defun section-calibration (asked)
  (banner "3. A calibration map, fitted on half of the tickets")
  (let* ((predictions (loop for (nil . damaged) in *labelled*
                            for (p) in asked
                            collect (cons p damaged)))
         (half (floor (length predictions) 2))
         (map (ev:fit-platt-map (subseq predictions 0 half)))
         (held-out (subseq predictions half)))
    (flet ((brier (predictions)
             (/ (loop for (p . true) in predictions
                      sum (ev:brier-score (list (cons :true p) (cons :false (- 1 p)))
                                          (if true :true :false)))
                (length predictions))))
      (format t "  slope ~,3f intercept ~,3f from ~d tickets~%"
              (ev:platt-map-slope map) (ev:platt-map-intercept map) half)
      (format t "  held-out Brier score (lower is better): raw ~,3f, calibrated ~,3f (~d tickets)~%"
              (brier held-out)
              (brier (loop for (p . true) in held-out
                           collect (cons (ev:calibrate map p) true)))
              (length held-out))
      (format t "  Too few tickets for a verdict on the model; it shows the calls.~%"))))

;;; 4-5: hosted formats. The request is what we send; the reply is canned.

(defun shorten (text &optional (n 620))
  (if (> (length text) n)
      (concatenate 'string (subseq text 0 n) " ...")
      text))

(defun canned (status body &optional retry-after)
  "A request function that prints the request and answers BODY."
  (lambda (method url &key headers content)
    (declare (ignore headers))
    (format t "  ~a ~a~%  ~a~%" method url (shorten content))
    (values status body retry-after)))

(defun photo ()
  (dec:make-decision-image
   :octets (coerce '(137 80 78 71 13 10 26 10) '(vector (unsigned-byte 8)))
   :format :png))

(defun section-hosted ()
  (banner "4. An image, a yes/no question and a box, for hosted Jev (canned reply)")
  (mapc #'show-answer
        (answers (dbh:make-jev-decision-backend
                  :api-key "demo" :default-model "jev-1.16.0"
                  :request-fn (canned 200 "{\"model\":\"jev-1.16.0\",\"answers\":{
\"there\":{\"type\":\"noul\",\"noul\":0.97},
\"mug\":{\"type\":\"box\",\"box\":{\"top\":0.25,\"bottom\":0.82,\"left\":0.44,\"right\":0.84},\"confidence\":0.92}}}"))
                 (list (cons "photo" (photo)))
                 '(:type :noul :id :there :instructions "Is there a mug in `photo`?")
                 '(:type :box :id :mug :instructions "the mug in `photo`")))
  (banner "5. OpenAI Decisions API: another format, one question refused (canned reply)")
  (mapc #'show-answer
        (answers (dbh:make-openai-decision-backend
                  :api-key "demo"
                  :request-fn (canned 200 "{\"model\":\"gpt-6-luna\",\"answers\":[
{\"type\":\"predicate\",\"name\":\"damaged\",\"probability\":0.95},
{\"type\":\"refusal\",\"name\":\"who\"}]}"))
                 (list (cons "photo" (photo)))
                 '(:type :noul :id :damaged :instructions "Is the item in the photo damaged?")
                 '(:type :noul :id :who :instructions "Is this person a celebrity?"))))

(defun section-failures (backend)
  (banner "6. Failures and restarts")
  (handler-case (answers backend "no image here" '(:type :box :id :mug :instructions "the mug"))
    (dec:decision-unsupported (c)
      (format t "  box question to a text model, refused before the call:~%    ~a~%" c)))
  (let* ((calls 0)
         (busy (dbh:make-http-decision-backend
                :request-fn (lambda (&rest args)
                              (declare (ignore args))
                              (if (= 1 (incf calls))
                                  (values 429 "{\"detail\":\"slow down\"}" "1")
                                  (values 200 "{\"model\":\"m\",\"answers\":{\"q\":{\"type\":\"noul\",\"noul\":0.5}}}"))))))
    (handler-bind ((dec:decision-rate-limited
                     (lambda (c)
                       (format t "  ~a~%    -> wait, then the RETRY restart~%" c)
                       (sleep (dec:decision-rate-limited-retry-after c))
                       (dec:retry c))))
      (answers busy "s" '(:type :noul :id :q)))
    (format t "    answered on call ~d~%" calls))
  (let ((broken (dbh:make-http-decision-backend
                 :request-fn (constantly nil))))
    (setf (dbh:http-decision-request-fn broken)
          (lambda (&rest args)
            (declare (ignore args))
            (values 200 "{\"model\":\"m\",\"answers\":{\"q\":{\"type\":\"noul\"}}}")))
    (handler-bind ((dec:decision-schema-error
                     (lambda (c)
                       (format t "  an answer without its probability is an error, not 0:~%    ~a~%" c)
                       (use-value (dec:make-decision-result :model "none" :answers nil) c))))
      (format t "    USE-VALUE gave ~d answers~%"
              (length (answers broken "s" '(:type :noul :id :q)))))))

(defun section-llm (url)
  (banner "7. A chat model as a decision model")
  (if (null url)
      (format t "  skipped: set HARNESS_CHAT_URL to an OpenAI-compatible server~%")
      (let* ((backend (decision-protocol/llm:make-llm-decision-backend
                       (llm-protocol-openai:make-openai-compat-backend
                        :base-url url :api-key nil)))
             (items (loop for (ticket . damaged) in *labelled*
                          for answer = (first (answers backend ticket
                                                       '(:type :noul :id :q
                                                         :instructions "Is the item damaged?")))
                          collect (cons (mass answer) (if damaged :true :false))))
             (right (count-if (lambda (item)
                                (> (cdr (assoc (cdr item) (car item))) 1/2))
                              items))
             (temperature (ev:fit-temperature items)))
        (flet ((loss (items)
                 (/ (loop for (mass . outcome) in items sum (ev:log-loss mass outcome))
                    (length items))))
          (format t "  one token per question, read from the letters A and B~%")
          (format t "  ~d of ~d tickets right~%" right (length items))
          (format t "  fitted temperature ~,2f: log loss ~,3f -> ~,3f on the same tickets~%"
                  temperature (loss items)
                  (loss (loop for (mass . outcome) in items
                              collect (cons (ev:temper-mass mass temperature) outcome))))))))

(defun shapes ()
  "data/shapes.png: a red circle at 380 130 520 270 and a blue rectangle at
60 300 200 420 (left top right bottom) in 640x480."
  (with-open-file (in (asdf:system-relative-pathname "harness-demos-decisions"
                                                     "data/shapes.png")
                      :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      (dec:make-decision-image :octets octets :format :png))))

(defun ask-live (backend state &rest questions)
  (let ((result (dec:decide backend (list :state state :questions questions))))
    (mapc #'show-answer (dec:decision-result-answers result))
    (format t "  model ~a, ~d input tokens~%"
            (dec:decision-result-model result)
            (dec:decision-usage-input-tokens (dec:decision-result-usage result)))))

(defun section-hosted-live ()
  (banner "8. Hosted services, live")
  (flet ((questions ()
           '((:type :noul :id :damaged :instructions "Is the item damaged?")
             (:type :score :id :mood :instructions "How upset is the customer?"
              :criteria ("calm" "annoyed" "furious"))))
         (key-p (name)
           (let ((value (uiop:getenv name)))
             (or (and value (plusp (length value)))
                 (progn (format t "  ~a is not set: skipped~%" name) nil)))))
    (let ((photo (list (cons "photo" (shapes))))
          (circle '(:type :noul :id :red-circle
                    :instructions "Is there a red circle in `photo`?"))
          (triangle '(:type :noul :id :green-triangle
                      :instructions "Is there a green triangle in `photo`?")))
      (when (key-p "GEMINI_API_KEY")
        (let ((backend (dbh:make-gemini-decision-backend)))
          (apply #'ask-live backend *ticket* (questions))
          (ask-live backend photo circle triangle)))
      (when (key-p "OPENAI_API_KEY")
        (let ((backend (dbh:make-openai-decision-backend)))
          (apply #'ask-live backend *ticket* (questions))
          (ask-live backend photo circle triangle)))
      (when (key-p "TYPESAFE_API_KEY")
        (let ((backend (dbh:make-jev-decision-backend :default-model "jev-1.16.0")))
          (apply #'ask-live backend *ticket* (questions))
          (ask-live backend photo circle triangle
                    '(:type :box :id :circle-box
                      :instructions "the red circle in `photo`"))
          (format t "  the circle was drawn at 380 130 520 270~%"))))))

(defun section-media-and-order ()
  (banner "9. A spoken call, a PDF, and the order of the options, live")
  (flet ((file (name)
           (with-open-file (in (asdf:system-relative-pathname
                                "harness-demos-decisions"
                                (concatenate 'string "data/" name))
                               :element-type '(unsigned-byte 8))
             (let ((octets (make-array (file-length in)
                                       :element-type '(unsigned-byte 8))))
               (read-sequence octets in)
               octets)))
         (key-p (name) (plusp (length (uiop:getenv name)))))
    (if (key-p "GEMINI_API_KEY")
        (let ((backend (dbh:make-gemini-decision-backend)))
          (ask-live backend
                    (list (cons "call" (dec:make-decision-media
                                        :kind :audio :media-type "audio/wav"
                                        :octets (file "call.wav"))))
                    '(:type :choice :id :colour :instructions "What colour is the broken item?"
                      :criteria (:red "" :green "" :blue "")))
          (ask-live backend
                    (list (cons "invoice" (dec:make-decision-media
                                           :kind :document :octets (file "invoice.pdf"))))
                    '(:type :noul :id :paid :instructions "Is the invoice paid?")))
        (format t "  GEMINI_API_KEY is not set: skipped~%"))
    (if (key-p "OPENAI_API_KEY")
        (let ((runs (mapcar #'mass
                            (dec:permute
                             (dbh:make-openai-decision-backend)
                             '(:state "The mug arrived with a small chip. The customer says it is fine."
                               :questions ((:type :choice :id :route
                                            :instructions "What should support do?"
                                            :criteria (:refund "Send the money back"
                                                       :nothing "No action"
                                                       :replace "Send a new one"))))
                             :route :n-perm 3))))
          (dolist (run runs)
            (format t "  ~{~a~^  ~}~%"
                    (loop for (key . p) in run
                          collect (format nil "~(~a~) ~,2f" key p))))
          (format t "  gpt-6-luna, same question in three orders: largest shift ~,2f~%"
                  (reduce #'max (ev:option-order-spread runs) :key #'cdr)))
        (format t "  OPENAI_API_KEY is not set: skipped~%"))))

(defun run-demos (&key (url (or (uiop:getenv "HARNESS_DECISION_URL")
                                "http://127.0.0.1:8019"))
                    (model (or (uiop:getenv "HARNESS_DECISION_MODEL")
                               "ggml-org/Julia-1-GGUF")))
  (let ((dotenv (uiop:getenv "HARNESS_DOTENV")))
    (when dotenv
      (cl-stack-config:load-dotenv dotenv)))
  (setf http-protocol:*http-backend* (http-backend-async:make-async-backend)
        event-protocol:*event-backend* (event-backend-libuv:make-libuv-backend))
  (format t "~{~a ~a~^, ~}~%"
          (loop for name in '("decision-protocol" "decision-backend-http" "eval-protocol")
                collect name collect (asdf:component-version (asdf:find-system name))))
  (let* ((backend (dbh:make-http-decision-backend
                   :base-url url :default-model model :capabilities '(:batch)))
         (asked (ask-all backend)))
    (section-live backend)
    (section-label-free backend asked)
    (section-calibration asked)
    (section-hosted)
    (progn
      (section-failures backend)
      (section-llm (uiop:getenv "HARNESS_CHAT_URL"))
      (section-hosted-live)
      (section-media-and-order)))
  (values))
