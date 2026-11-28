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
;; - `imenu` navigation for functions, structs, enums, constants, and tests

;;; Code:

(require 'compile)
(require 'prog-mode)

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
    ;; Paired delimiters
    (modify-syntax-entry ?\( "()" st)
    (modify-syntax-entry ?\) ")(" st)
    (modify-syntax-entry ?\[ "(]" st)
    (modify-syntax-entry ?\] ")[" st)
    (modify-syntax-entry ?\{ "(}" st)
    (modify-syntax-entry ?\} "){" st)
    st)
  "Syntax table for `marvin-mode'.")

(defconst marvin--syntax-propertize-function
  (syntax-propertize-rules
   ("`"
    (0 (prog1 (string-to-syntax "|")
         (let ((ppss (save-excursion (syntax-ppss (match-beginning 0)))))
           (unless (or (nth 3 ppss) (nth 4 ppss))
             ;; Mark backslashes inside the raw string as punctuation
             (let ((close (save-excursion (search-forward "`" (point-max) t))))
               (when close
                 (save-excursion
                   (goto-char (match-end 0))
                   (while (search-forward "\\" (1- close) t)
                     (put-text-property (1- (point)) (point)
                                        'syntax-table (string-to-syntax ".")))))))))))))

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

;; ---------- Imenu ----------

(defvar marvin-imenu-generic-expression
  '(("Functions" "^[ \t]*\\(?:priv[ \t]+\\)?\\(?:inline[ \t]+\\|noinline[ \t]+\\)?\\(?:extern[ \t]+[^ \t]+[ \t]+\\)?fn[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1)
    ("Structs"   "^[ \t]*\\(?:priv[ \t]+\\)?struct[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1)
    ("Enums"     "^[ \t]*\\(?:priv[ \t]+\\)?enum[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1)
    ("Constants" "^[ \t]*\\(?:priv[ \t]+\\)?const[ \t]+\\([A-Za-z_][A-Za-z0-9_]*\\)" 1)
    ("Tests"     "^[ \t]*test[ \t]+\"\\([^\"]+\\)\"" 1))
  "Imenu patterns for `marvin-mode'.")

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
  (setq-local syntax-propertize-function marvin--syntax-propertize-function)
  (setq-local font-lock-defaults '(marvin-font-lock-keywords))
  (setq-local imenu-generic-expression marvin-imenu-generic-expression)
  (setq-local electric-indent-chars (append '(?\{ ?\} ?\( ?\) ?\[ ?\] ?\n) electric-indent-chars))
  (add-hook 'before-save-hook #'marvin--before-save-hook nil t))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.marv\\'" . marvin-mode))

(provide 'marvin-mode)
;;; marvin-mode.el ends here
