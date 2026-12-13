;;; nav.el --- marvin-mode tests: syntax, movement by declaration and expression, M-. -*- lexical-binding: t; -*-
;; Run by run.sh: emacs -Q --batch -L .. -l nav.el -- <repo root> <marvin> <scratch dir>
(require 'marvin-mode)
(require 'ert)
(require 'cl-lib)
(require 'eglot)
(require 'imenu)
(require 'which-func)

(defconst marvin-nav-root (nth 1 command-line-args-left))
(defconst marvin-nav-marvin (nth 2 command-line-args-left))
(defconst marvin-nav-tmp (nth 3 command-line-args-left))
(setq command-line-args-left nil)

(defconst marvin-nav-source "\
use std.math

// The size of a tile, in pixels.
// (two lines of documentation)
const TILE: f32 = 16.0
priv const NAMES = [3]str{
    \"a{\",
    \"b\",   // a brace in a comment: {
    \"c\",
}

counter: i64
priv total := 0

struct Game {
    score: i64
    name: str
}

enum Kind {
    Small,
    Large,
}

// A raw string with brackets, a quote and a line that looks like a declaration.
const SHADER = `
fn not_a_declaration() {
    path = \"C:\\dir\\
`

const EMPTY = ``

priv inline fn brace(c: u8) -> bool {
    // it's `{` or `}`: don't count these { { {
    return c == '{' || c == '}' || c == '\"' || c == '`' || c == '\\''
}

extern \"libc.so.6\" fn getpid() -> i32
extern LIBC errno: i32

fn step(g: *Game,
    dt: f32) -> f32 {
    total := g.score +
        1
    for i in 0..3 {
        @outer loop {
            if brace(NAMES[i][0]) {
                break @outer
            }
        }
    }
    return f32(total) * dt
}

when TARGET_OS == Linux {
    const SEP = \"/\"

    // Opens the thing.
    priv fn open_it(name: str) -> bool {
        return len(name) > 0
    }
} else {
    const SEP = \"\\\\\"
}

test \"step adds one\" {
    g := Game{score: 1}
    assert step(&g, 1.0) == 2.0
}
"
  "A source with every kind of declaration and the lexical forms that can mislead an editor.")

(defmacro marvin-nav-with (&rest body)
  "Run BODY in a `marvin-mode' buffer that holds `marvin-nav-source'."
  (declare (indent 0))
  `(with-temp-buffer
     (insert marvin-nav-source)
     (marvin-mode)
     (goto-char (point-min))
     ,@body))

(defun marvin-nav-at (text &optional offset)
  "Move to the start of the first TEXT in the buffer, plus OFFSET characters."
  (goto-char (point-min))
  (search-forward text)
  (goto-char (+ (match-beginning 0) (or offset 0))))

(defun marvin-nav-line ()
  "The text of the line point is on."
  (buffer-substring-no-properties (line-beginning-position) (line-end-position)))

(defun marvin-nav-keys (keys)
  "Run the command KEYS is bound to, as a user would."
  (let ((cmd (key-binding (kbd keys))))
    (setq this-command cmd)
    (call-interactively cmd)
    (setq last-command cmd)))

;; ---------- the syntax table ----------

(ert-deftest marvin-nav-syntax-of-the-sources ()
  "No file of the compiler, the library or the examples leaves a bracket, string or comment open."
  (let ((files 0))
    (dolist (dir '("src" "src/opt" "src/x86" "src/arm64" "src/wasm" "std" "examples"))
      (dolist (f (directory-files (expand-file-name dir marvin-nav-root) t "\\.marv\\'"))
        (with-temp-buffer
          (insert-file-contents f)
          (marvin-mode)
          (let ((ppss (syntax-ppss (point-max))))
            (setq files (1+ files))
            (should (equal (list f (car ppss) (nth 3 ppss) (nth 4 ppss)) (list f 0 nil nil)))))))
    (should (> files 100))))

(ert-deftest marvin-nav-raw-strings ()
  "A raw string is one string: its quotes, backslashes and brackets do not count."
  (marvin-nav-with
    (marvin-nav-at "fn not_a_declaration")
    (should (eq (nth 3 (syntax-ppss)) t))
    (marvin-nav-at "const SHADER = " 15)
    (forward-sexp 1)
    (should (looking-back "\\\\\n`" (- (point) 3)))
    (should (looking-at-p "\n\nconst EMPTY"))
    ;; the empty raw string (it used to make `syntax-propertize' fail)
    (marvin-nav-at "``")
    (forward-sexp 1)
    (should (eolp))
    (should-not (nth 3 (syntax-ppss)))
    ;; a backtick in a comment or in a character literal opens nothing
    (marvin-nav-at "return c ==")
    (should (equal (list (car (syntax-ppss)) (nth 3 (syntax-ppss)) (nth 4 (syntax-ppss)))
                   '(1 nil nil)))
    (end-of-line)
    (should (equal (list (car (syntax-ppss)) (nth 3 (syntax-ppss))) '(1 nil)))))

(ert-deftest marvin-nav-raw-string-edited-in-the-middle ()
  "Text typed inside a raw string of several lines stays part of the string."
  (marvin-nav-with
    (syntax-ppss (point-max))
    (marvin-nav-at "fn not_a_declaration")
    (insert "x := \"{\\\n")
    (should (eq (nth 3 (syntax-ppss)) t))
    (should (equal (list (car (syntax-ppss (point-max))) (nth 3 (syntax-ppss (point-max))))
                   '(0 nil)))
    (marvin-nav-at "fn step")
    (should (marvin--decl-start-p))))

;; ---------- C-M-a, C-M-e ----------

(ert-deftest marvin-nav-beginning-of-defun ()
  "C-M-a goes to the start of the declaration around point, then to the ones before it."
  (marvin-nav-with
    (marvin-nav-at "break @outer")
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "fn step(g: *Game,"))
    (should (bolp))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "extern LIBC errno: i32"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "extern \"libc.so.6\" fn getpid() -> i32"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "priv inline fn brace(c: u8) -> bool {"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "const EMPTY = ``"))
    ;; (over the raw string: its `fn' line is not a declaration)
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "const SHADER = `"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "enum Kind {"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "struct Game {"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "priv total := 0"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "counter: i64"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "priv const NAMES = [3]str{"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "const TILE: f32 = 16.0"))
    ;; nothing before it: the beginning of the buffer
    (marvin-nav-keys "C-M-a")
    (should (bobp))))

(ert-deftest marvin-nav-beginning-of-defun-places ()
  "C-M-a from a struct field, a wrapped signature, a `when' and a test."
  (marvin-nav-with
    (marvin-nav-at "name: str")
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "struct Game {"))
    (marvin-nav-at "dt: f32) -> f32")
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "fn step(g: *Game,"))
    (marvin-nav-at "\"b\",")
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "priv const NAMES = [3]str{"))
    ;; a declaration inside a top-level `when' is one too
    (marvin-nav-at "return len(name)")
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "    priv fn open_it(name: str) -> bool {"))
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "    const SEP = \"/\""))
    (marvin-nav-at "assert step")
    (marvin-nav-keys "C-M-a")
    (should (equal (marvin-nav-line) "test \"step adds one\" {"))
    ;; with an argument
    (marvin-nav-at "assert step")
    (beginning-of-defun 3)
    (should (equal (marvin-nav-line) "    priv fn open_it(name: str) -> bool {"))
    ;; forward to the start of the next one
    (marvin-nav-at "break @outer")
    (beginning-of-defun -1)
    (should (equal (marvin-nav-line) "    const SEP = \"/\""))))

(ert-deftest marvin-nav-end-of-defun ()
  "C-M-e goes to the end of the declaration around point, then to the ends after it."
  (marvin-nav-with
    (marvin-nav-at "break @outer")
    (marvin-nav-keys "C-M-e")
    (should (equal (buffer-substring-no-properties (line-beginning-position 0) (point))
                   "}\n"))
    (should (looking-at-p "\nwhen TARGET_OS"))
    (marvin-nav-keys "C-M-e")
    (should (looking-back "const SEP = \"/\"\n" (line-beginning-position 0)))
    (marvin-nav-keys "C-M-e")
    (should (looking-back "len(name) > 0\n    }\n" (line-beginning-position -1)))
    ;; a wrapped signature, a constant of several lines, a raw string, one line
    (marvin-nav-at "fn step")
    (marvin-nav-keys "C-M-e")
    (should (looking-at-p "\nwhen TARGET_OS"))
    (marvin-nav-at "priv const NAMES")
    (marvin-nav-keys "C-M-e")
    (should (looking-at-p "\ncounter: i64"))
    (marvin-nav-at "const SHADER")
    (marvin-nav-keys "C-M-e")
    (should (looking-at-p "\nconst EMPTY"))
    (marvin-nav-at "extern \"libc")
    (marvin-nav-keys "C-M-e")
    (should (looking-at-p "extern LIBC errno"))
    ;; from the documentation of a declaration: the end of that declaration
    (marvin-nav-at "// The size of a tile")
    (marvin-nav-keys "C-M-e")
    (should (looking-at-p "priv const NAMES"))
    ;; the last one, then the end of the buffer
    (marvin-nav-at "assert step")
    (marvin-nav-keys "C-M-e")
    (should (eobp))))

(ert-deftest marvin-nav-declarations-of-the-sources ()
  "Every top-level line of src/ and std/ that declares something is found, with its extent.
The declarations follow one another with only blank lines and comments in between, and
moving by C-M-a from the end of a file visits the same ones as moving forward."
  (let ((decls 0))
    (dolist (dir '("src" "std"))
      (dolist (f (directory-files (expand-file-name dir marvin-nav-root) t "\\.marv\\'"))
        (with-temp-buffer
          (insert-file-contents f)
          (marvin-mode)
          (let (forward backward (last-end (point-min)))
            (goto-char (point-min))
            (let ((more (or (marvin--decl-start-p) (marvin--next-decl))))
              (while more
                (push (point) forward)
                ;; between the last declaration and this one: no code at column 0 but `use',
                ;; `when' and the `}' that closes one
                (save-excursion
                  (let ((here (point)))
                    (goto-char last-end)
                    (while (re-search-forward "^[^ \t\n/}]" here t)
                      (beginning-of-line)
                      (should (or (looking-at-p "\\(?:use\\|when\\)\\_>")
                                  (list f (line-number-at-pos) (marvin-nav-line))))
                      (end-of-line))))
                (let ((depth (car (syntax-ppss))))
                  (save-excursion
                    (marvin-end-of-defun)
                    (should (equal (list f (line-number-at-pos) (car (syntax-ppss)))
                                   (list f (line-number-at-pos) depth)))
                    (setq last-end (point))))
                (setq more (marvin--next-decl))))
            (goto-char (point-max))
            (while (marvin--prev-decl)
              (push (point) backward))
            (setq decls (+ decls (length forward)))
            (should (equal (list f (nreverse forward)) (list f backward)))
            ;; the ones at column 0 are exactly the lines a search for the keywords finds
            (goto-char (point-min))
            (let ((n 0))
              (while (re-search-forward
                      "^\\(?:priv \\)?\\(?:\\(?:inline\\|noinline\\) \\)?\\(?:fn\\|struct\\|enum\\|const\\) "
                      nil t)
                (unless (nth 3 (syntax-ppss))
                  (setq n (1+ n))
                  (should (or (memq (line-beginning-position) backward)
                              (list f (line-number-at-pos))))))
              (setq decls (+ decls n)))))))
    (should (> decls 10000))))

;; ---------- C-M-h, narrow-to-defun, which-function, Imenu ----------

(ert-deftest marvin-nav-mark-and-narrow ()
  "C-M-h marks the declaration, its documentation and the blank line before, as in other modes.
C-x n d narrows to the declaration."
  (marvin-nav-with
    (transient-mark-mode 1)
    (marvin-nav-at "return c ==")
    (marvin-nav-keys "C-M-h")
    (should (equal (buffer-substring-no-properties (region-beginning) (region-end))
                   (concat "\npriv inline fn brace(c: u8) -> bool {\n"
                           "    // it's `{` or `}`: don't count these { { {\n"
                           "    return c == '{' || c == '}' || c == '\"' || c == '`' || c == '\\''\n"
                           "}\n")))
    (deactivate-mark)
    (marvin-nav-at "const TILE" 3)
    (marvin-nav-keys "C-M-h")
    (should (equal (buffer-substring-no-properties (region-beginning) (region-end))
                   (concat "\n// The size of a tile, in pixels.\n"
                           "// (two lines of documentation)\n"
                           "const TILE: f32 = 16.0\n")))
    (deactivate-mark)
    (marvin-nav-at "break @outer")
    (narrow-to-defun)
    (should (equal (buffer-substring-no-properties (point-min) (+ (point-min) 8)) "fn step("))
    (should (equal (buffer-substring-no-properties (- (point-max) 25) (point-max))
                   "return f32(total) * dt\n}\n"))
    (widen)
    (marvin-nav-at "Small,")
    (narrow-to-defun)
    (should (equal (buffer-string) "enum Kind {\n    Small,\n    Large,\n}\n"))))

(ert-deftest marvin-nav-current-defun ()
  "The name of the declaration around point, for `which-function-mode' and `C-x 4 a'."
  (marvin-nav-with
    (marvin-nav-at "break @outer")
    (should (equal (marvin-current-defun) "step"))
    (should (equal (add-log-current-defun) "step"))
    (should (equal (which-function) "step"))
    (marvin-nav-at "return len(name)")
    (should (equal (marvin-current-defun) "open_it"))
    (should (equal (which-function) "open_it"))
    (marvin-nav-at "name: str")
    (should (equal (marvin-current-defun) "Game"))
    (marvin-nav-at "assert step")
    (should (equal (marvin-current-defun) "step adds one"))
    ;; between two declarations: none
    (marvin-nav-at "when TARGET_OS")
    (should-not (marvin-current-defun))
    (marvin-nav-at "use std.math")
    (should-not (marvin-current-defun))))

(ert-deftest marvin-nav-imenu ()
  "The Imenu index has every declaration once, and none from a raw string or a body."
  (marvin-nav-with
    (let ((index (funcall imenu-create-index-function)))
      (should (equal (mapcar (lambda (group) (cons (car group) (mapcar #'car (cdr group)))) index)
                     '(("Functions" "brace" "getpid" "step" "open_it")
                       ("Structs" "Game")
                       ("Enums" "Kind")
                       ("Constants" "TILE" "NAMES" "SHADER" "EMPTY" "SEP" "SEP")
                       ("Variables" "counter" "total" "errno")
                       ("Tests" "step adds one"))))
      (goto-char (cdr (assoc "step" (cdr (assoc "Functions" index)))))
      (should (equal (marvin-nav-line) "fn step(g: *Game,")))))

;; ---------- C-M-f, C-M-b, C-M-u, C-M-d, C-M-k ----------

(ert-deftest marvin-nav-sexp-commands ()
  "Movement by expression over brackets, strings, character literals, comments and labels."
  (marvin-nav-with
    ;; C-M-f over a body with braces in a comment and in character literals
    (marvin-nav-at "priv inline fn brace")
    (end-of-line)
    (backward-char 1)
    (marvin-nav-keys "C-M-f")
    (should (looking-back "'\\\\''\n}" (- (point) 7)))
    (marvin-nav-keys "C-M-b")
    (should (looking-at-p "{\n    // it's"))
    ;; C-M-f over each character literal
    (marvin-nav-at "'{' ||")
    (dolist (lit '("'{'" "'}'" "'\"'" "'`'" "'\\''"))
      (skip-chars-forward "c |=")
      (let ((from (point)))
        (marvin-nav-keys "C-M-f")
        (should (equal (buffer-substring-no-properties from (point)) lit))))
    ;; a string with a brace, a parameter list of two lines, an index, a label
    (marvin-nav-at "\"a{\"")
    (marvin-nav-keys "C-M-f")
    (should (looking-at-p ",\n    \"b\""))
    (marvin-nav-at "(g: *Game,")
    (marvin-nav-keys "C-M-f")
    (should (looking-at-p " -> f32 {"))
    (marvin-nav-keys "C-M-b")
    (should (looking-at-p "(g: \\*Game,"))
    (marvin-nav-at "NAMES[i][0]")
    (marvin-nav-keys "C-M-f")
    (should (looking-at-p "\\[i\\]\\[0\\]"))
    (marvin-nav-keys "C-M-f")
    (marvin-nav-keys "C-M-f")
    (should (looking-at-p ") {"))
    (marvin-nav-at "@outer loop")
    (marvin-nav-keys "C-M-f")
    (should (looking-at-p " loop {"))
    (marvin-nav-at "break @outer" 12)
    (marvin-nav-keys "C-M-b")
    (should (looking-at-p "@outer\n"))
    (forward-char 1)
    (should (equal (thing-at-point 'symbol t) "outer"))
    ;; C-M-u from the innermost block out to the function, C-M-d back in
    (marvin-nav-at "break @outer")
    (marvin-nav-keys "C-M-u")
    (should (looking-at-p "{\n                break"))
    (marvin-nav-keys "C-M-u")
    (should (looking-at-p "{\n            if brace"))
    (marvin-nav-keys "C-M-u")
    (marvin-nav-keys "C-M-u")
    (should (looking-at-p "{\n    total := g.score"))
    (should-error (up-list -1) :type 'scan-error)
    (marvin-nav-keys "C-M-d")
    (should (looking-at-p "\n    total := g.score"))
    ;; (C-M-d skips the comment with its braces)
    (marvin-nav-at "priv inline fn brace")
    (marvin-nav-keys "C-M-d")
    (should (looking-at-p "c: u8)"))
    (marvin-nav-keys "C-M-u")
    (marvin-nav-keys "C-M-f")
    (marvin-nav-keys "C-M-d")
    (should (looking-at-p "\n    // it's"))
    ;; C-M-k kills one expression
    (marvin-nav-at "[3]str{" 6)
    (marvin-nav-keys "C-M-k")
    (should (equal (marvin-nav-line) "priv const NAMES = [3]str"))
    (marvin-nav-at "(g: *Game,")
    (marvin-nav-keys "C-M-k")
    (should (equal (marvin-nav-line) "fn step -> f32 {"))))

;; ---------- M-a, M-e, M-k ----------

(defconst marvin-nav-statements "\
fn step(g: *Game) -> f32 {
    total := g.score +
        1
    // A comment.  Two sentences of it.
    if total > 3 {
        total = 0   // reset
        print(total)
    } else {
        total += 1
    }

    x := foo(a,
        b)
    return f32(total)
}
"
  "A function for the tests of movement by statement.")

(ert-deftest marvin-nav-statements ()
  "M-e and M-a move by statement; in a comment, by sentence."
  (with-temp-buffer
    (insert marvin-nav-statements)
    (marvin-mode)
    (cl-flet ((here () (list (line-number-at-pos) (current-column)))
              (at (text &optional off)
                (goto-char (point-min))
                (search-forward text)
                (goto-char (+ (match-beginning 0) (or off 0)))))
      ;; forward: a wrapped statement, a whole if / else, a call of two lines, the last one,
      ;; then out to the end of the function
      (at "total :=")
      (let (ends)
        (dotimes (_ 5)
          (marvin-nav-keys "M-e")
          (push (here) ends))
        (should (equal (nreverse ends) '((3 9) (10 5) (13 10) (14 21) (15 1)))))
      ;; inside a block: its statements (before a comment at the end of the line), then the
      ;; end of the statement the block belongs to
      (at "total = 0")
      (let (ends)
        (dotimes (_ 3)
          (marvin-nav-keys "M-e")
          (push (here) ends))
        (should (equal (nreverse ends) '((6 17) (7 20) (10 5)))))
      ;; backward
      (at "return f32" 9)
      (let (starts)
        (dotimes (_ 5)
          (marvin-nav-keys "M-a")
          (push (here) starts))
        (should (equal (nreverse starts) '((14 4) (12 4) (5 4) (2 4) (1 0)))))
      (at "total += 1" 3)
      (let (starts)
        (dotimes (_ 2)
          (marvin-nav-keys "M-a")
          (push (here) starts))
        ;; (the start of the whole if / else, not the `} else {' line)
        (should (equal (nreverse starts) '((9 8) (5 4)))))
      (at "b)")
      (marvin-nav-keys "M-a")
      (should (equal (here) '(12 4)))
      (at "1\n")
      (marvin-nav-keys "M-a")
      (should (equal (here) '(2 4)))
      ;; in a comment: sentences of text
      (at "A comment.")
      (marvin-nav-keys "M-e")
      (should (looking-back "A comment\\." (line-beginning-position)))
      (marvin-nav-keys "M-e")
      (should (looking-back "Two sentences of it\\." (line-beginning-position)))
      ;; M-k kills to the end of the statement
      (at "x := foo")
      (marvin-nav-keys "M-k")
      (should (looking-at-p "\n    return f32"))
      (should (equal (current-kill 0) "x := foo(a,\n        b)")))))

(ert-deftest marvin-nav-statements-of-the-sources ()
  "In src/lsp.marv, M-e from the start of every declaration is its end, and M-a comes back."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "src/lsp.marv" marvin-nav-root))
    (marvin-mode)
    (let ((n 0)
          (more (or (marvin--decl-start-p) (marvin--next-decl))))
      (while more
        (let ((start (point))
              (end (save-excursion (marvin-end-of-defun) (skip-chars-backward " \t") (point))))
          (unless (save-excursion (goto-char end) (nth 4 (syntax-ppss)))
            (setq n (1+ n))
            (forward-sentence 1)
            (should (equal (list (line-number-at-pos start) (point)) (list (line-number-at-pos start) end)))
            (forward-sentence -1)
            (should (equal (point) start)))
          (goto-char start))
        (setq more (marvin--next-decl)))
      (should (> n 50)))))

;; ---------- M-. ----------

(defun marvin-nav-write (dir files)
  "Write FILES, a list of (NAME . TEXT), under DIR."
  (dolist (f files)
    (let ((path (expand-file-name (car f) dir)))
      (make-directory (file-name-directory path) t)
      (with-temp-file path
        (insert (cdr f))))))

(defconst marvin-nav-program
  '(("main.marv" . "use std.crypto
use \"types.marv\"
use \"parts/sim.marv\"

fn main() {
    g := Game{score: 1}
    h := sha256_new()
    print(step(&g), h.buf_len)
}
")
    ("types.marv" . "struct Game {
    score: i64
}

// One more point.
fn bonus(g: *Game) -> i64 {
    return g.score + 1
}
")
    ;; includes nothing: its names come from the program main.marv is
    ("parts/sim.marv" . "fn step(g: *Game) -> i64 {
    extra := abs(-1)
    h := sha256_new()
    return bonus(g) + extra + h.buf_len
}
"))
  "A program of three files; parts/sim.marv is not one on its own.")

(defun marvin-nav-definition (text)
  "Do M-. on the first TEXT of the buffer; return (FILE LINE-TEXT) of where it leads."
  (marvin-nav-at text)
  (let ((xref-prompt-for-identifier nil)
        (xref-show-definitions-function
         (lambda (fetcher _alist)
           (xref-pop-to-location (car (funcall fetcher)) nil))))
    (save-current-buffer
      (marvin-nav-keys "M-.")
      (list (file-name-nondirectory buffer-file-name) (marvin-nav-line)))))

(ert-deftest marvin-nav-definition-without-server ()
  "M-. with no language server: a local, a declaration of the buffer, one of another file."
  (let ((dir (expand-file-name "search/" marvin-nav-tmp)))
    (marvin-nav-write dir marvin-nav-program)
    (with-current-buffer (find-file-noselect (expand-file-name "parts/sim.marv" dir))
      (should-not (bound-and-true-p eglot--managed-mode))
      (should (equal (marvin-nav-definition "extra + h") '("sim.marv" "    extra := abs(-1)")))
      (should (equal (marvin-nav-definition "g) + extra") '("sim.marv" "fn step(g: *Game) -> i64 {")))
      ;; on a keyword at the very start of a declaration: nothing, and no error of the search
      (should-error (marvin-nav-definition "fn step") :type 'user-error)
      (kill-buffer))
    (with-current-buffer (find-file-noselect (expand-file-name "main.marv" dir))
      (should (equal (marvin-nav-definition "Game{score") '("types.marv" "struct Game {")))
      (should (equal (marvin-nav-definition "main()") '("main.marv" "fn main() {")))
      ;; not in the project: an error, not a wrong place
      (should-error (marvin-nav-definition "sha256_new") :type 'user-error)
      (kill-buffer))))

(ert-deftest marvin-nav-definition-with-eglot ()
  "M-. through `marvin lsp': other files of the program, the library, and the search as a fallback."
  (let* ((dir (expand-file-name "eglot/" marvin-nav-tmp))
         (cache (expand-file-name "cache/" marvin-nav-tmp))
         (bin (expand-file-name "away/bin/marvin" marvin-nav-tmp))
         (marvin-marvin-command bin)
         (process-environment (cons (concat "XDG_CACHE_HOME=" cache) process-environment))
         (eglot-sync-connect 20)
         (eglot-extend-to-xref t))
    ;; a copy of the compiler with no checkout around it: the library comes from the cache
    (make-directory (file-name-directory bin) t)
    (copy-file marvin-nav-marvin bin t)
    (marvin-nav-write dir marvin-nav-program)
    (with-current-buffer (find-file-noselect (expand-file-name "parts/sim.marv" dir))
      (call-interactively #'eglot)
      (let ((server (eglot-current-server)))
        (should server)
        (unwind-protect
            (progn
              ;; the file is analysed as part of main.marv: no "unknown function `bonus`"
              (let ((n 0))
                (while (and (< n 30) (null (flymake-diagnostics)))
                  (accept-process-output nil 0.1)
                  (setq n (1+ n))))
              (should-not (flymake-diagnostics))
              (should (equal (marvin-nav-definition "bonus(g)")
                             '("types.marv" "fn bonus(g: *Game) -> i64 {")))
              (should (equal (marvin-nav-definition "Game) -> i64") '("types.marv" "struct Game {")))
              (should (equal (marvin-nav-definition "extra + h") '("sim.marv" "    extra := abs(-1)")))
              ;; the library: a module the program includes, and the prelude
              (should (equal (marvin-nav-definition "sha256_new")
                             '("crypto.marv" "fn sha256_new() -> Sha256 {")))
              (should (string-prefix-p cache (buffer-file-name (get-file-buffer
                                                                (car (file-expand-wildcards
                                                                      (concat cache "marvin/lib-*/std/crypto.marv")))))))
              (should (equal (car (marvin-nav-definition "abs(-1)")) "prelude.marv"))
              ;; a syntax error: the server has no answer, the search of the sources does
              (goto-char (point-max))
              (insert "fn broken( {\n")
              (should (equal (marvin-nav-definition "bonus(g)")
                             '("types.marv" "fn bonus(g: *Game) -> i64 {")))
              (set-buffer-modified-p nil))
          (eglot-shutdown server))))))

(let ((stats (ert-run-tests-batch)))
  (kill-emacs (if (zerop (ert-stats-completed-unexpected stats)) 0 1)))
;;; nav.el ends here
