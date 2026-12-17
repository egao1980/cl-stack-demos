;;;; template-backend-jinja 0.11.0 on template-protocol 0.12.0: the center
;;;; filter, keyword keys iterated as their names, and the per-render value
;;;; budget (:total-value-size). Expected outputs: Jinja 3.1.6
;;;; (SandboxedEnvironment) for the same templates.

(in-package #:harness-demos-template-jinja)

(defparameter +aggregate+
  "{{ range(1000)|map('string')|map('indent', 400, true)|map('length')|sum }}"
  "1000 values, each about 400 characters: each one is under :value-size
1000, together they are 400 times that.")

(defun render-limited (source limits &key (mode :compile) (data (h)))
  (let ((tp:*template-compile-mode* mode)
        (env (j:make-jinja-environment :cache nil)))
    (tp:render-template (tp:compile-template source :env env) data :limits limits)))

(defun demo-budget ()
  (dolist (mode '(:compile :interpret))
    (let ((centred (render "{% for item in items %}[{{ item.name|center(8) }}]{% endfor %}"
                           :mode mode)))
      (out "~(~a~) center(8):       ~a~%" mode centred)
      (check centred "[  Tea   ][  Cups  ]" "center = Jinja 3.1.6"))
    (let ((keys (render "{% for k in user %}{{ k }}={{ user[k] }}{% if k == 'role' %}!{% endif %} {% endfor %}"
                        :mode mode
                        :data (h "user" (tp:template-dict '(:name "Ada" :role "admin"))))))
      (out "~(~a~) keyword keys:     ~a~%" mode keys)
      (check keys "name=Ada role=admin! " "keyword keys iterate as names = Jinja 3.1.6")))
  (out "~%Untrusted presets: :value-size ~:d, :total-value-size ~:d~%"
       (getf (tp:environment-limits (j:make-jinja-environment)) :value-size)
       (getf (tp:environment-limits (j:make-jinja-environment)) :total-value-size))
  (out "~%~a~%under (:value-size 1000 :total-value-size 100000):~%" +aggregate+)
  (dolist (mode '(:compile :interpret))
    (handler-case
        (progn (render-limited +aggregate+ '(:value-size 1000 :total-value-size 100000) :mode mode)
               (check :rendered :limited (format nil "~(~a~): the total stops it" mode)))
      (tp:template-limit-exceeded (c)
        (out "  ~(~a~): ~s, limit ~s ~:d~%" mode (type-of c)
             (tp:template-error-limit c) (tp:template-error-limit-value c))
        (check (tp:template-error-limit c) :total-value-size
               (format nil "~(~a~): the limit named" mode)))))
  (let ((lifted (handler-bind ((tp:template-limit-exceeded
                                 (lambda (c)
                                   (out "  CONTINUE on ~s: lifted for this render~%"
                                        (tp:template-error-limit c))
                                   (continue c))))
                  (render-limited +aggregate+ '(:value-size 1000 :total-value-size 100000)))))
    (out "  after CONTINUE:   ~a~%" lifted)
    (check lifted "402890" "CONTINUE renders Jinja's 402890")))
