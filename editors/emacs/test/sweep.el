;;; sweep.el --- marvin-mode tests: indentation against marvin fmt, and Eglot -*- lexical-binding: t; -*-
;; Run by run.sh: emacs -Q --batch -L .. -l sweep.el -- <repo root> <marvin> <scratch dir>
(require 'marvin-mode)
(require 'eglot)
(require 'cl-lib)

(defconst marvin-test-root (nth 1 command-line-args-left))
(defconst marvin-test-marvin (nth 2 command-line-args-left))
(defconst marvin-test-tmp (nth 3 command-line-args-left))
(setq command-line-args-left nil)

;; The one layout of marvin fmt that `marvin-indent-line' does not reproduce: the patterns of a
;; match arm wrapped after a comma (two lines of src/debug.marv).
(defconst marvin-test-allowed 2)

(defun marvin-test-indent ()
  "Re-indent every line of src/ and std/: `marvin fmt' laid them out, so nothing may move."
  (let ((lines 0) (bad 0))
    (dolist (dir '("src" "std"))
      (dolist (f (directory-files (expand-file-name dir marvin-test-root) t "\\.marv\\'"))
        (with-temp-buffer
          (insert-file-contents f)
          (marvin-mode)
          (while (not (eobp))
            (unless (looking-at-p "[ \t]*$")
              (let ((want (current-indentation)))
                (marvin-indent-line)
                (setq lines (1+ lines))
                (unless (= want (current-indentation))
                  (setq bad (1+ bad))
                  (message "%s:%d: indented to %d, marvin fmt has %d"
                           f (line-number-at-pos) (current-indentation) want)
                  (indent-line-to want))))
            (forward-line 1)))))
    (message "indent: %d lines, %d differ from marvin fmt (%d allowed)" lines bad marvin-test-allowed)
    (<= bad marvin-test-allowed)))

(defun marvin-test-lsp ()
  "Start `marvin lsp' through Eglot: a diagnostic, hover, and `marvin-fmt-buffer'."
  (let ((file (expand-file-name "main.marv" marvin-test-tmp))
        (marvin-marvin-command marvin-test-marvin)
        (eglot-sync-connect 10)
        (ok t))
    (with-temp-file file
      (insert "fn add(a: i64, b: i64) -> i64 {\nreturn a+b\n}\n\n"
              "fn main() {\n    print(add(1, 2), undefined_thing)\n}\n"))
    (find-file file)
    (condition-case err
        (call-interactively #'eglot)
      (error (message "lsp: %s" (error-message-string err))))
    (let ((srv (eglot-current-server)))
      (if (not srv)
          (progn (message "lsp: Eglot did not connect") (setq ok nil))
        (let ((n 0))
          (while (and (< n 50) (null (flymake-diagnostics)))
            (accept-process-output nil 0.1)
            (setq n (1+ n))))
        (unless (cl-some (lambda (d) (string-match-p "undefined_thing" (flymake-diagnostic-text d)))
                         (flymake-diagnostics))
          (message "lsp: no diagnostic for the unknown identifier")
          (setq ok nil))
        (goto-char (point-min))
        (search-forward "add(1")
        (backward-char 4)
        (let ((hover (format "%S" (jsonrpc-request srv :textDocument/hover
                                                   (eglot--TextDocumentPositionParams)))))
          (unless (string-match-p "fn add(a: i64, b: i64) -> i64" hover)
            (message "lsp: hover is %s" hover)
            (setq ok nil)))
        (eglot-shutdown srv)))
    (marvin-fmt-buffer)
    (unless (save-excursion (goto-char (point-min)) (search-forward "\n    return a + b\n" nil t))
      (message "fmt: marvin-fmt-buffer left %S" (buffer-string))
      (setq ok nil))
    (set-buffer-modified-p nil)
    (message "lsp and fmt: %s" (if ok "ok" "FAILED"))
    ok))

(let ((indent (marvin-test-indent))
      (lsp (marvin-test-lsp)))
  (kill-emacs (if (and indent lsp) 0 1)))
;;; sweep.el ends here
