;;; marvin-mode.el --- Major mode and LSP integration for Marvin (Marvin) -*- lexical-binding: t; -*-

;; Author: Marvin Contributors
;; Keywords: languages, marvin, marvin, lsp
;; Package-Requires: ((emacs "29.1"))

;;; Commentary:
;; Major mode for Marvin (.marv) source files with:
;; - Syntax highlighting (keywords, types, builtins, raw backtick strings,
;;   numbers, comments, and `// marvin fmt: off|on` directives)
;; - Indentation matching `marvin fmt` (4 spaces)
;; - Automatic `eglot` and `lsp-mode` registration for `marvin lsp`
;; - `marvin-fmt-buffer` (`C-c C-f`) and optional format-on-save (`marvin-format-on-save`)
;; - `marvin-check` (`C-c C-c`), `marvin-test` (`C-c C-t`), `marvin-run` (`C-c C-r`),
;;   `marvin-build` (`C-c C-b`) with clickable `compilation-mode` error patterns
;; - `beginning-of-defun' / `end-of-defun' (`C-M-a', `C-M-e', `C-M-h', `narrow-to-defun')
;;   by top-level declaration, also those inside a top-level `when'
;; - `M-a' / `M-e' / `M-k' by statement (by sentence inside a comment)
;; - `imenu` navigation for functions, structs, enums, constants, variables, and tests
;; - `M-.' through `marvin lsp' (Eglot or lsp-mode), and by a search of the project's
;;   declarations when no server answers

;;; Code:

(require 'cl-lib)
(require 'compile)
(require 'prog-mode)
(require 'xref)

(defgroup marvin nil
  "Support for Marvin (Marvin)."
  :group 'languages
  :prefix "marvin-")

(defcustom marvin-marvin-command "marvin"
  "Path or command name of the Marvin compiler (`marvin`)."
  :type 'string
  :group 'marvin)

(defcustom marvin-indent-offset 4
  "Number of spaces per indentation level in `marvin-mode' (matches `marvin fmt')."
  :type 'integer
  :safe #'integerp
  :group 'marvin)

(defcustom marvin-format-on-save nil
  "When non-nil, run `marvin-fmt-buffer' automatically before saving `.marv' files."
  :type 'boolean
  :safe #'booleanp
  :group 'marvin)

(defcustom marvin-enable-eglot t
  "When non-nil, register `marvin lsp' automatically with `eglot-server-programs'."
  :type 'boolean
  :group 'marvin)

;; ---------- Syntax Table & Raw String Propertization ----------

(defvar marvin-mode-syntax-table
  (let ((st (make-syntax-table)))
    ;; Operators and punctuation
    (dolist (c '(?+ ?- ?* ?% ?& ?| ?^ ?! ?< ?> ?= ?~ ?: ?\; ?, ?. ??))
      (modify-syntax-entry c "." st))
    ;; Comments: // ... to end of line
    (modify-syntax-entry ?/ ". 12b" st)
    (modify-syntax-entry ?\n "> b" st)
    ;; Strings and character literals
    (modify-syntax-entry ?\" "\"" st)
    (modify-syntax-entry ?' "\"" st)
    (modify-syntax-entry ?\\ "\\" st)
    ;; Underscore is part of symbols/identifiers
    (modify-syntax-entry ?_ "_" st)
    ;; `@label': one expression with its name, which stays a symbol of its own
    (modify-syntax-entry ?@ "'" st)
    ;; A backtick is a string delimiter only where `marvin--syntax-propertize' says so
    (modify-syntax-entry ?` "." st)
    ;; Paired delimiters
    (modify-syntax-entry ?\( "()" st)
    (modify-syntax-entry ?\) ")(" st)
    (modify-syntax-entry ?\[ "(]" st)
    (modify-syntax-entry ?\] ")[" st)
    (modify-syntax-entry ?\{ "(}" st)
    (modify-syntax-entry ?\} "){" st)
    st)
  "Syntax table for `marvin-mode'.")

(defun marvin--propertize-raw-string (end)
  "Mark the rest of the raw string point is in, up to END.
Its backslashes are ordinary characters, and its closing backtick (when
it comes before END) is a string delimiter.  Leaves point after it."
  (let ((close (save-excursion (search-forward "`" end t))))
    (while (search-forward "\\" (if close (1- close) end) t)
      (put-text-property (1- (point)) (point) 'syntax-table (string-to-syntax ".")))
    (if (not close)
        (goto-char end)
      (put-text-property (1- close) close 'syntax-table (string-to-syntax "|"))
      (goto-char close))))

(defun marvin--syntax-propertize (start end)
  "Give the raw strings between START and END their syntax.
A raw string is written between backticks and may span lines.  A backtick
inside a comment, a string or a character literal is left alone."
  (goto-char start)
  (let ((ppss (syntax-ppss)))
    ;; START may be inside a raw string that began before it
    (when (and (nth 3 ppss) (eq (char-after (nth 8 ppss)) ?`))
      (marvin--propertize-raw-string end)))
  (while (search-forward "`" end t)
    (let ((ppss (save-excursion (syntax-ppss (1- (point))))))
      (unless (or (nth 3 ppss) (nth 4 ppss))
        (put-text-property (1- (point)) (point) 'syntax-table (string-to-syntax "|"))
        (marvin--propertize-raw-string end)))))

;; ---------- Font Lock ----------

(defconst marvin--keywords
  '("fn" "struct" "enum" "const" "priv" "use" "when"
    "if" "else" "match" "for" "in" "by" "while" "loop"
    "break" "continue" "return" "defer" "assert" "test"
    "extern" "inline" "noinline")
  "Marvin language keywords.")

(defconst marvin--primitive-types
  '("i8" "i16" "i32" "i64" "u8" "u16" "u32" "u64"
    "f32" "f64" "bool" "str" "never"
    "vec2" "vec3" "vec4" "quat" "mat4"
    "Opt" "Vec" "Map" "Region")
  "Marvin built-in and core generic types.")

(defconst marvin--constants
  '("true" "false" "nil" "Some" "None"
    "TARGET_OS" "TARGET_ARCH" "Linux" "Windows" "MacOS" "X86_64" "Arm64")
  "Marvin built-in constants and core enum variants.")

(defconst marvin--builtins
  '("print" "put" "putf" "eprint" "eput" "flush"
    "fmt" "fmtf" "fmti" "hex" "to_base"
    "len" "sizeof" "offsetof" "variant_count"
    "std140_size" "std430_size" "hlsl_cbuffer_size"
    "cast" "ptr" "mkslice" "memcopy" "memfill" "copy" "fill"
    "hash" "clone" "panic" "embed" "exit" "args" "env_get"
    "alloc" "new" "vec" "vec_of" "vec_fill" "map"
    "mark" "release" "region" "enter" "leave" "reset" "region_free" "mem_used"
    "sort" "sort_by" "min" "max" "abs" "floor" "ceil" "swap" "reverse"
    "sqrt" "fabs" "fmin" "fmax"
    "popcnt" "ctz" "clz" "bswap" "rotl" "rotr" "mulhi" "sat_add" "sat_sub"
    "syscall" "atomic_load" "atomic_store" "atomic_swap" "atomic_add"
    "atomic_sub" "atomic_and" "atomic_or" "atomic_xor" "atomic_cas" "atomic_fence")
  "Marvin compiler builtins and prelude functions.")

(defvar marvin-font-lock-keywords
  `(
    ;; Formatter directives: // marvin fmt: off / on
    ("//[ \t]*marvin fmt:[ \t]*\\(?:off\\|on\\)\\b.*" 0 font-lock-preprocessor-face t)
    ;; Declaration names
    ("\\_<fn\\_>[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1 font-lock-function-name-face)
    ("\\_<\\(?:struct\\|enum\\)\\_>[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1 font-lock-type-face)
    ("\\_<const\\_>[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1 font-lock-constant-face)
    ;; Module path in `use std.foo`
    ("\\_<use\\_>[ \t]+\\(std\\.[A-Za-z_][A-Za-z0-9_]*\\)" 1 font-lock-constant-face)
    ;; Keywords
    (,(regexp-opt marvin--keywords 'symbols) . font-lock-keyword-face)
    ;; Primitive and core types
    (,(regexp-opt marvin--primitive-types 'symbols) . font-lock-type-face)
    ;; Built-in constants
    (,(regexp-opt marvin--constants 'symbols) . font-lock-constant-face)
    ;; Built-in functions (followed by `(` or `[`)
    (,(concat "\\_<" (regexp-opt marvin--builtins t) "\\_>[ \t]*[(\\[]") 1 font-lock-builtin-face)
    ;; Loop labels `@name`
    ("@[A-Za-z_][A-Za-z0-9_]*" . font-lock-constant-face)
    ;; CamelCase type identifiers
    ("\\_<[A-Z][A-Za-z0-9_]*\\_>" . font-lock-type-face)
    ;; Function calls `foo(`
    ("\\_<\\([a-z_][A-Za-z0-9_]*\\)\\_>[ \t]*(" 1 font-lock-function-name-face)
    ;; Numeric literals (hex, binary, octal, decimal, float)
    ("\\_<0[xX][0-9A-Fa-f_]+\\_>" . font-lock-constant-face)
    ("\\_<0[bB][01_]+\\_>" . font-lock-constant-face)
    ("\\_<0[oO][0-7_]+\\_>" . font-lock-constant-face)
    ("\\_<[0-9][0-9_]*\\(?:\\.[0-9_]+\\)?\\(?:[eE][+-]?[0-9_]+\\)?\\_>" . font-lock-constant-face))
  "Font-lock rules for `marvin-mode'.")

;; ---------- Indentation ----------

(defun marvin--prev-code-line-ends-cont-p ()
  "Return non-nil if the previous code line ends with a continuation operator."
  (save-excursion
    (beginning-of-line)
    (let ((found nil))
      (while (and (not found) (not (bobp)))
        (forward-line -1)
        (let ((line (string-trim
                     (replace-regexp-in-string
                      "//.*$" ""
                      (buffer-substring-no-properties (line-beginning-position)
                                                      (line-end-position))))))
          (unless (string-empty-p line)
            (setq found
                  (string-match-p
                   "\\(?:[-+*/%^&|=]\\|<=\\|>=\\|<<\\|>>\\|->\\|=>\\)\\'"
                   line))
            (unless found
              (setq found 'no)))))
      (and found (not (eq found 'no))))))

(defun marvin--block-indent (open)
  "Return the indentation of the statement that holds the bracket at OPEN.
That is the line of OPEN itself, unless the line is the tail of a wrapped
signature or condition (`b: i64) -> T {', `    y > 0 {'): then it is the
line the wrapped construct starts on."
  (save-excursion
    (goto-char open)
    (let ((depth (car (syntax-ppss)))
          ppss)
      (back-to-indentation)
      (while (and (> (car (setq ppss (syntax-ppss))) depth) (nth 1 ppss))
        (goto-char (nth 1 ppss))
        (back-to-indentation))
      (if (marvin--prev-code-line-ends-cont-p)
          (max 0 (- (current-indentation) marvin-indent-offset))
        (current-indentation)))))

(defun marvin--trailing-comment-column (col)
  "Return COL if the comment block above ends a line of code at column COL.
The lines above may be more comment lines at COL; the first one that is
not must carry a trailing comment there."
  (save-excursion
    (let (result done)
      (while (and (not done) (zerop (forward-line -1)))
        (back-to-indentation)
        (unless (and (looking-at-p "//") (= (current-column) col))
          (setq done t)
          (end-of-line)
          (let ((ppss (syntax-ppss)))
            (when (nth 4 ppss)
              (goto-char (nth 8 ppss))
              (when (= (current-column) col)
                (setq result col))))))
      result)))

(defun marvin--calculate-indent ()
  "Return the column the current line should be indented to, or nil to keep it.
Like `marvin fmt', a line inside brackets is one level deeper than the
statement that holds the innermost open bracket (so `f(T{' opens a single
level), a closing bracket lines up with that statement, and a line after
one that ends in a binary operator is one level deeper again."
  (save-excursion
    (back-to-indentation)
    (let* ((ppss (syntax-ppss))
           (open (nth 1 ppss))
           (open-indent (and open (marvin--block-indent open))))
      (cond
       ;; Inside a multiline raw string: leave the text alone
       ((nth 3 ppss) nil)
       ;; A comment that continues the trailing comment of the line above
       ((and (looking-at-p "//")
             (marvin--trailing-comment-column (current-column)))
        nil)
       ((looking-at-p "[])}]") (or open-indent 0))
       (t
        (let ((base (if open (+ open-indent marvin-indent-offset) 0)))
          (if (and (marvin--prev-code-line-ends-cont-p)
                   ;; no second level for `f(a +' / `    b)': the wrapped
                   ;; argument list is the continuation already
                   (or (null open)
                       (eq (char-after open) ?\{)
                       (save-excursion
                         (goto-char (1+ open))
                         (looking-at-p "[ \t]*\\(?://.*\\)?$"))))
              (+ base marvin-indent-offset)
            base)))))))

(defun marvin-indent-line ()
  "Indent current line according to Marvin (`marvin fmt') rules."
  (interactive)
  (let ((savep (> (current-column) (current-indentation)))
        (indent (marvin--calculate-indent)))
    (when indent
      (if savep
          (save-excursion (indent-line-to indent))
        (indent-line-to indent)))))

;; ---------- Declarations: defun movement, Imenu ----------

;; The top-level forms (src/parser.marv, `decl'): `fn', `struct', `enum', `const', a variable
;; (`name: T', `name := value'), `test "name"', `use', `when'; `priv', `inline' / `noinline'
;; and `extern LIB' stand in front.  The ones with a name are the "defuns"; those inside a
;; top-level `when' count too.

(defconst marvin--decl-regexp
  (concat "^[ \t]*\\(?:priv[ \t]+\\)?"
          "\\(?:\\(?:inline\\|noinline\\)[ \t]+\\)?"
          "\\(?:extern[ \t]+\\(?:\"[^\"\n]*\"\\|[A-Za-z_][A-Za-z0-9_]*\\)[ \t]+\\)?"
          "\\(?:\\(fn\\|struct\\|enum\\|const\\)[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)"
          "\\|\\(test\\)[ \t]+\"\\([^\"\n]*\\)\""
          "\\|\\([A-Za-z_][A-Za-z0-9_]*\\)[ \t]*:\\)")
  "A line that starts a declaration, if it is at top level.
Groups: 1 the keyword and 2 the name, or 3 `test' and 4 its name, or 5
the name of a variable.  See `marvin--top-level-p'.")

(defun marvin--top-level-p (pos)
  "Non-nil if POS is at top level.
That is outside all brackets except the braces of top-level `when' blocks."
  (save-excursion
    (let ((ppss (syntax-ppss pos))
          (ok t))
      (and (not (nth 3 ppss))
           (not (nth 4 ppss))
           (dolist (open (nth 9 ppss) ok)
             (goto-char open)
             (unless (and (eq (char-after) ?\{)
                          (progn
                            (back-to-indentation)
                            (looking-at-p
                             "\\(?:}[ \t]*else[ \t]+\\)?when\\_>\\|}[ \t]*else[ \t]*{")))
               (setq ok nil)))))))

(defun marvin--decl-start-p ()
  "Non-nil if a declaration starts on the line point is at the beginning of.
Sets the match data to that of `marvin--decl-regexp'."
  (and (marvin--top-level-p (save-excursion (back-to-indentation) (point)))
       (looking-at marvin--decl-regexp)))

(defun marvin--prev-decl ()
  "Move to the start of the nearest declaration that begins before point.
Return non-nil if there is one; else move to the beginning of the buffer."
  (let ((orig (point))
        found)
    (end-of-line)
    (while (and (not found) (re-search-backward marvin--decl-regexp nil 'move))
      (setq found (and (< (point) orig) (marvin--decl-start-p))))
    found))

(defun marvin--next-decl ()
  "Move to the start of the nearest declaration that begins after point's line.
Return non-nil if there is one; else move to the end of the buffer."
  (let (found)
    (end-of-line)
    (while (and (not found) (re-search-forward marvin--decl-regexp nil 'move))
      (beginning-of-line)
      (unless (setq found (marvin--decl-start-p))
        (end-of-line)))
    found))

(defun marvin-beginning-of-defun (&optional arg)
  "Move backward to the start of a declaration, ARG times.
Forward to the start of the next one if ARG is negative.
The value of `beginning-of-defun-function' in `marvin-mode'."
  (let ((arg (or arg 1))
        (found t))
    (dotimes (_ (abs arg))
      (unless (if (> arg 0) (marvin--prev-decl) (marvin--next-decl))
        (setq found nil)))
    found))

(defun marvin--line-continues-p ()
  "Non-nil if the code of the line point is on ends in an operator or a comma."
  (save-excursion
    (end-of-line)
    (let ((ppss (syntax-ppss)))
      (when (nth 4 ppss)
        (goto-char (nth 8 ppss))))
    (skip-chars-backward " \t")
    (and (not (bolp))
         (memq (char-before) '(?+ ?- ?* ?/ ?% ?^ ?& ?| ?= ?< ?> ?, ?.)))))

(defun marvin--end-of-construct (base)
  "Move to the end of the declaration or statement point is in.
BASE is the bracket depth it starts at.  The end is the end of the first
line after which no bracket or raw string of it is open and which does
not end in an operator."
  (let (done)
    (while (not done)
      (end-of-line)
      (let ((ppss (syntax-ppss)))
        (condition-case nil
            (cond
             ((nth 3 ppss)
              (goto-char (nth 8 ppss))
              (forward-sexp 1))
             ((> (car ppss) base)
              (goto-char (nth base (nth 9 ppss)))
              (forward-sexp 1))
             ((and (not (eobp)) (marvin--line-continues-p))
              (forward-line 1))
             (t (setq done t)))
          (scan-error
           (goto-char (point-max))
           (setq done t)))))))

(defun marvin-end-of-defun ()
  "Move from the start of a declaration to its end.
The value of `end-of-defun-function' in `marvin-mode'."
  (marvin--end-of-construct (car (syntax-ppss (line-beginning-position)))))

;; ---------- Statements: M-a, M-e, M-k ----------

;; A statement ends with its line, unless a bracket is open or the line ends in an operator;
;; `if c {' ... `} else {' ... `}' is one statement, and the ones in its blocks are statements
;; too.  In a comment or a string the commands move by sentences of text.

(defun marvin--end-of-statement ()
  "Move to the end of the statement point is in or before.
From the end of the last statement of a block: to the end of the
statement the block belongs to."
  (forward-comment (buffer-size))
  (unless (eobp)
    (when (memq (char-after) '(?\) ?\] ?\}))
      (forward-char 1))
    (marvin--end-of-construct (car (syntax-ppss)))
    ;; before a comment at the end of the line
    (let ((ppss (syntax-ppss)))
      (when (nth 4 ppss)
        (goto-char (nth 8 ppss))))
    (skip-chars-backward " \t")))

(defun marvin--beginning-of-statement ()
  "Move to the start of the statement point is in or after.
From the start of the first statement of a block: to the start of the
statement the block belongs to."
  (forward-comment (- (buffer-size)))
  (unless (bobp)
    (when (memq (char-before) '(?\( ?\[ ?\{))
      (backward-char 1))
    (let ((depth (car (syntax-ppss)))
          done)
      (while (not done)
        (back-to-indentation)
        (let ((ppss (syntax-ppss)))
          (cond
           ;; the line starts inside a bracket of the statement: to the line that opens it
           ((> (car ppss) depth)
            (goto-char (nth depth (nth 9 ppss))))
           ((nth 3 ppss)
            (goto-char (nth 8 ppss)))
           ((and (marvin--prev-code-line-ends-cont-p)
                 (zerop (forward-line -1)))
            (while (and (looking-at-p "[ \t]*$") (zerop (forward-line -1)))))
           (t (setq done t))))))))

(defun marvin-forward-sentence (&optional arg)
  "Move forward to the end of a statement, ARG times; backward if ARG is negative.
In a comment or a string: by sentences of its text.
The value of `forward-sentence-function' in `marvin-mode'."
  (let ((arg (or arg 1)))
    (if (nth 8 (syntax-ppss))
        (forward-sentence-default-function arg)
      (dotimes (_ (abs arg))
        (if (> arg 0)
            (marvin--end-of-statement)
          (marvin--beginning-of-statement))))))

(defun marvin--decl-name ()
  "The name of the declaration `marvin--decl-start-p' just matched."
  (or (match-string-no-properties 2)
      (match-string-no-properties 4)
      (match-string-no-properties 5)))

(defun marvin-current-defun ()
  "Return the name of the declaration point is in, or nil.
The value of `add-log-current-defun-function' in `marvin-mode'."
  (save-excursion
    (let ((orig (point)))
      (end-of-line)
      (when (marvin--prev-decl)
        (let ((name (marvin--decl-name)))
          (marvin-end-of-defun)
          (and (<= orig (point)) name))))))

(defun marvin-imenu-create-index ()
  "Return the Imenu index of the buffer: its declarations, by kind."
  (let (fns structs enums consts vars tests)
    (save-excursion
      (goto-char (point-min))
      (when (bolp)
        (forward-line -1))
      (let ((more (if (marvin--decl-start-p) t (marvin--next-decl))))
        (while more
          (let ((item (cons (marvin--decl-name) (point)))
                (kind (or (match-string-no-properties 1) (match-string-no-properties 3))))
            (pcase kind
              ("fn" (push item fns))
              ("struct" (push item structs))
              ("enum" (push item enums))
              ("const" (push item consts))
              ("test" (push item tests))
              (_ (push item vars))))
          (setq more (marvin--next-decl)))))
    (cl-loop for (title . items) in `(("Functions" . ,fns) ("Structs" . ,structs)
                                      ("Enums" . ,enums) ("Constants" . ,consts)
                                      ("Variables" . ,vars) ("Tests" . ,tests))
             when items collect (cons title (nreverse items)))))

;; ---------- Compilation Error Pattern ----------

(defconst marvin-compilation-error-regexp
  '("^\\([^:\n]+\\.marv\\):\\([0-9]+\\):\\([0-9]+\\): \\(?:\\(warning\\)\\|error\\):"
    1 2 3 (4))
  "Compilation error regex for `marvin' diagnostics.")

(with-eval-after-load 'compile
  (add-to-list 'compilation-error-regexp-alist-alist (cons 'marvin marvin-compilation-error-regexp))
  (add-to-list 'compilation-error-regexp-alist 'marvin))

;; ---------- Formatting & Compiler Commands ----------

(defun marvin-fmt-buffer ()
  "Format the current buffer using `marvin fmt -'."
  (interactive)
  (let* ((marvin (or (executable-find marvin-marvin-command) marvin-marvin-command))
         (orig-buf (current-buffer))
         (out-buf (get-buffer-create " *marvin-fmt-out*"))
         (err-buf (get-buffer-create " *marvin-fmt-err*"))
         (err-file (make-temp-file "marvin-fmt-err-")))
    (unwind-protect
        (progn
          (with-current-buffer out-buf (erase-buffer))
          (let ((exit-code
                 (call-process-region (point-min) (point-max)
                                      marvin nil (list out-buf err-file) nil
                                      "fmt" "-")))
            (if (eq exit-code 0)
                (unless (zerop (compare-buffer-substrings orig-buf nil nil out-buf nil nil))
                  (if (fboundp 'replace-buffer-contents)
                      (replace-buffer-contents out-buf)
                    (let ((pt (point))
                          (ws (window-start)))
                      (erase-buffer)
                      (insert-buffer-substring out-buf)
                      (goto-char (min pt (point-max)))
                      (set-window-start nil (min ws (point-max))))))
              (with-current-buffer err-buf
                (erase-buffer)
                (insert-file-contents err-file)
                (message "marvin fmt failed: %s" (string-trim (buffer-string)))))))
      (when (file-exists-p err-file)
        (delete-file err-file)))))

(defun marvin--before-save-hook ()
  "Format buffer before save when `marvin-format-on-save' is non-nil."
  (when marvin-format-on-save
    (marvin-fmt-buffer)))

(defun marvin--compile-file (subcmd &optional extra-args)
  "Run `marvin SUBCMD EXTRA-ARGS <current-file>' in `compilation-mode'."
  (unless buffer-file-name
    (user-error "Buffer is not visiting a file"))
  (save-buffer)
  (let ((cmd (mapconcat #'shell-quote-argument
                        (append (list marvin-marvin-command subcmd)
                                extra-args
                                (list buffer-file-name))
                        " ")))
    (compile cmd)))

(defun marvin-check ()
  "Run `marvin check -W' on the current file."
  (interactive)
  (marvin--compile-file "check" '("-W")))

(defun marvin-test ()
  "Run `marvin test' on the current file."
  (interactive)
  (marvin--compile-file "test"))

(defun marvin-run ()
  "Run `marvin run' on the current file."
  (interactive)
  (marvin--compile-file "run"))

(defun marvin-build ()
  "Run `marvin build' on the current file."
  (interactive)
  (marvin--compile-file "build"))

;; ---------- LSP Registration (Eglot & lsp-mode) ----------

(defvar eglot-server-programs)
(defvar lsp-language-id-configuration)
(declare-function lsp-register-client "lsp-mode")
(declare-function make-lsp-client "lsp-mode")
(declare-function lsp-stdio-connection "lsp-mode")
(declare-function lsp-activate-on "lsp-mode")

(defun marvin--eglot-contact (_interactive)
  "Return the command list for Eglot to start `marvin lsp'."
  (list marvin-marvin-command "lsp"))

(with-eval-after-load 'eglot
  (when marvin-enable-eglot
    (add-to-list 'eglot-server-programs
                 '(marvin-mode . marvin--eglot-contact))))

(with-eval-after-load 'lsp-mode
  (when (fboundp 'lsp-register-client)
    (add-to-list 'lsp-language-id-configuration '(marvin-mode . "marvin"))
    (lsp-register-client
     (make-lsp-client
      :new-connection (lsp-stdio-connection (lambda () (list marvin-marvin-command "lsp")))
      :activation-fn (lsp-activate-on "marvin")
      :server-id 'marvin-lsp))))

;; ---------- Go to definition (xref) ----------

;; `M-.' asks the language server when Eglot manages the buffer.  Where it has no answer (no
;; server, or a file it cannot analyse because of a syntax error), the declaration is searched
;; for by name: a local of the function around point, then the declarations of the buffer and
;; of the project's other files.  lsp-mode binds its own commands and is not involved here.

(defvar eglot--managed-mode)

(defun marvin--xref-backend ()
  "The xref backend of `marvin-mode' buffers."
  'marvin)

(defun marvin--eglot-xref (generic &rest args)
  "Call the xref method GENERIC of Eglot's backend with ARGS.
Nil if Eglot does not manage the buffer or the server cannot be asked."
  (when (bound-and-true-p eglot--managed-mode)
    (condition-case nil
        (apply generic 'eglot args)
      (error nil))))

(defun marvin--project-files ()
  "The Marvin files to search for a declaration.
Those of the buffer's directory, then those of its project; without a
project, those of the two directories above."
  (let* ((dir (expand-file-name default-directory))
         (pattern "\\`[^.].*\\.marv\\'")
         (near (directory-files dir t pattern))
         (project (project-current nil dir))
         (rest (if project
                   (cl-remove-if-not (lambda (f) (string-suffix-p ".marv" f))
                                     (mapcar #'expand-file-name (project-files project)))
                 (let* ((up (file-name-directory (directory-file-name dir)))
                        (up2 (and up (file-name-directory (directory-file-name up)))))
                   (append (and up (directory-files up t pattern))
                           (and up2 (not (equal up2 up)) (directory-files up2 t pattern)))))))
    (delete-dups (append near rest))))

(defun marvin--decl-of-regexp (name)
  "A regexp for the line that declares NAME at top level."
  (concat "^[ \t]*\\(?:priv[ \t]+\\)?"
          "\\(?:\\(?:inline\\|noinline\\)[ \t]+\\)?"
          "\\(?:extern[ \t]+\\(?:\"[^\"\n]*\"\\|[A-Za-z_][A-Za-z0-9_]*\\)[ \t]+\\)?"
          "\\(?:\\(?:fn\\|struct\\|enum\\|const\\)[ \t]+\\)?"
          "\\(" (regexp-quote name) "\\)\\_>"))

(defun marvin--decls-in-buffer (name file)
  "The xref items of the declarations of NAME in the current buffer.
It has the text of FILE."
  (let ((re (marvin--decl-of-regexp name))
        items)
    (save-excursion
      (save-restriction
        (widen)
        (goto-char (point-min))
        (while (re-search-forward re nil t)
          (let ((col (- (match-beginning 1) (line-beginning-position)))
                (line (line-number-at-pos)))
            (when (save-excursion
                    (beginning-of-line)
                    (and (marvin--decl-start-p) (equal (marvin--decl-name) name)))
              (push (xref-make (string-trim (buffer-substring-no-properties
                                             (line-beginning-position) (line-end-position)))
                               (xref-make-file-location file line col))
                    items))))))
    (nreverse items)))

(defun marvin--local-definition (name)
  "The xref item of the local NAME of the declaration around point, or nil.
That is the first `NAME:' or `NAME :=' in it before point: a parameter or
a variable."
  (when buffer-file-name
    (save-excursion
      (let ((orig (point))
            (re (concat "\\_<\\(" (regexp-quote name) "\\)\\_>[ \t]*:"))
            found)
        (end-of-line)
        (when (marvin--prev-decl)
          (while (and (not found) (< (point) orig) (re-search-forward re orig t))
            (let ((ppss (save-excursion (syntax-ppss (match-beginning 1)))))
              (unless (or (nth 3 ppss) (nth 4 ppss))
                (setq found (match-beginning 1)))))
          (when found
            (goto-char found)
            (list (xref-make (string-trim (buffer-substring-no-properties
                                           (line-beginning-position) (line-end-position)))
                             (xref-make-file-location buffer-file-name (line-number-at-pos)
                                                      (current-column))))))))))

(defun marvin--search-definitions (name)
  "The xref items of the declarations of NAME, found by searching the sources."
  (or (marvin--local-definition name)
      (let ((here (and buffer-file-name (expand-file-name buffer-file-name)))
            items)
        (when here
          (setq items (marvin--decls-in-buffer name here)))
        (dolist (file (marvin--project-files))
          (unless (equal file here)
            (let ((open (get-file-buffer file)))
              (if open
                  (with-current-buffer open
                    (setq items (append items (marvin--decls-in-buffer name file))))
                (with-temp-buffer
                  (insert-file-contents file)
                  (when (save-excursion (search-forward name nil t))
                    (delay-mode-hooks (marvin-mode))
                    (setq items (append items (marvin--decls-in-buffer name file)))))))))
        items)))

(cl-defmethod xref-backend-identifier-at-point ((_backend (eql 'marvin)))
  (let ((sym (thing-at-point 'symbol t)))
    (and sym (string-match-p "\\`[A-Za-z_][A-Za-z0-9_]*\\'" sym) sym)))

(cl-defmethod xref-backend-definitions ((_backend (eql 'marvin)) identifier)
  (or (marvin--eglot-xref #'xref-backend-definitions identifier)
      (marvin--search-definitions (substring-no-properties identifier))))

(cl-defmethod xref-backend-references ((_backend (eql 'marvin)) identifier)
  (or (marvin--eglot-xref #'xref-backend-references identifier)
      (xref-matches-in-files (concat "\\_<" (regexp-quote (substring-no-properties identifier))
                                     "\\_>")
                             (marvin--project-files))))

(cl-defmethod xref-backend-apropos ((_backend (eql 'marvin)) pattern)
  (marvin--eglot-xref #'xref-backend-apropos pattern))

(cl-defmethod xref-backend-identifier-completion-table ((_backend (eql 'marvin)))
  (or (marvin--eglot-xref #'xref-backend-identifier-completion-table)
      (let (names)
        (dolist (group (marvin-imenu-create-index) names)
          (unless (equal (car group) "Tests")
            (setq names (append (mapcar #'car (cdr group)) names)))))))

;; ---------- Keymap & Major Mode ----------

(defvar marvin-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-f") #'marvin-fmt-buffer)
    (define-key map (kbd "C-c C-c") #'marvin-check)
    (define-key map (kbd "C-c C-t") #'marvin-test)
    (define-key map (kbd "C-c C-r") #'marvin-run)
    (define-key map (kbd "C-c C-b") #'marvin-build)
    map)
  "Keymap for `marvin-mode'.")

;;;###autoload
(define-derived-mode marvin-mode prog-mode "Marvin"
  "Major mode for editing Marvin (Marvin) source code."
  :syntax-table marvin-mode-syntax-table
  :group 'marvin
  (setq-local comment-start "// ")
  (setq-local comment-end "")
  (setq-local comment-start-skip "//+\\s-*")
  (setq-local indent-tabs-mode nil)
  (setq-local tab-width marvin-indent-offset)
  (setq-local indent-line-function #'marvin-indent-line)
  (setq-local syntax-propertize-function #'marvin--syntax-propertize)
  (setq-local font-lock-defaults '(marvin-font-lock-keywords))
  (setq-local parse-sexp-ignore-comments t)
  (setq-local open-paren-in-column-0-is-defun-start nil)
  (setq-local beginning-of-defun-function #'marvin-beginning-of-defun)
  (setq-local end-of-defun-function #'marvin-end-of-defun)
  (setq-local add-log-current-defun-function #'marvin-current-defun)
  (setq-local forward-sentence-function #'marvin-forward-sentence)
  (setq-local imenu-create-index-function #'marvin-imenu-create-index)
  ;; (in front of Eglot's backend, which it asks first: see `xref-backend-definitions')
  (add-hook 'xref-backend-functions #'marvin--xref-backend -90 t)
  (setq-local electric-indent-chars (append '(?\{ ?\} ?\( ?\) ?\[ ?\] ?\n) electric-indent-chars))
  (add-hook 'before-save-hook #'marvin--before-save-hook nil t))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.marv\\'" . marvin-mode))

(provide 'marvin-mode)
;;; marvin-mode.el ends here
