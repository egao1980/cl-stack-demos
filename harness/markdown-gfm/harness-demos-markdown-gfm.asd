(defsystem "harness-demos-markdown-gfm"
  :version "0.1.0"
  :description "Demo of markdown-protocol 0.3.0: a GFM note (setext heading, task list, footnote, www autolink, table, strikethrough) parsed with +GFM-EXTENSIONS+, its AST, WRITE-MARKDOWN, and a re-parse that gives an EQUAL AST"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "markdown-protocol" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
