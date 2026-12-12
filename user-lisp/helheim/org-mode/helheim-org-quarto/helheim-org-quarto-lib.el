;;; helheim-org-quarto-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Options and helpers for `helheim-org-quarto'.
;; M-x customize-group RET helheim-org-quarto lists the options.
;;
;;; Code:

(require 'cl-lib)
(require 'transient)

;;; Options

;;;###autoload
(defgroup helheim-org-quarto nil
  "Export Org documents to Quarto (ox-quarto), preview and render them."
  :group 'helheim
  :prefix "helheim-org-quarto-")

;;;###autoload
(defcustom helheim-org-quarto-frontmatter-defaults "execute:\n  cache: true"
  "YAML added to the front matter of every exported .qmd file, or nil.
Each top-level key is added only when the document's own front matter
\(#+QUARTO_FRONTMATTER, #+QUARTO_OPTIONS) does not have it.  The default
caches the results of code cells, so a render runs only the cells that
changed.  With the Jupyter engine this needs the `jupyter-cache' Python
package.  Read at each export."
  :type '(choice (const :tag "Nothing" nil)
                 (string :tag "YAML"))
  :group 'helheim-org-quarto)

;;;###autoload
(defcustom helheim-org-quarto-expand-noweb t
  "Whether <<name>> references are expanded in exported Quarto cells.
Quarto runs every exported cell, so a cell must hold the code itself.
Non-nil expands a reference in every block that would expand it when
executed (`:noweb' \"yes\", \"no-export\", \"eval\").  Read at each
export."
  :type 'boolean
  :group 'helheim-org-quarto)

;;;###autoload
(defcustom helheim-org-quarto-org-evaluates nil
  "Whether Org runs source blocks when exporting to Quarto.
Nil: Quarto runs the code when it renders, and Org runs none, not even
blocks with `:exports results' or a session; results already in the
Org file are exported as they are.  Non-nil: Org evaluates as for any
other export.  Export on save never runs code.  Read at each export."
  :type 'boolean
  :group 'helheim-org-quarto)

;;;###autoload
(defcustom helheim-org-quarto-languages
  '(("sh" . "bash") ("shell" . "bash") ("elisp" . "emacs-lisp"))
  "Quarto cell language of Org block languages whose name differs.
Applied after `jupyter-LANG' becomes LANG (see
`helheim-org-quarto-strip-jupyter-prefix')."
  :type '(alist :key-type (string :tag "Org language")
                :value-type (string :tag "Quarto language"))
  :group 'helheim-org-quarto)

;;;###autoload
(defcustom helheim-org-quarto-strip-jupyter-prefix t
  "Whether `jupyter-python' blocks become `python' cells, and so on.
Quarto knows the language, not the emacs-jupyter block name."
  :type 'boolean
  :group 'helheim-org-quarto)

;;;###autoload
(defcustom helheim-org-quarto-export-on-save t
  "Whether saving an Org file re-exports it while Quarto previews it.
Only while a `quarto preview' started from this file runs: the .qmd is
written again and the preview re-renders.  Org runs no code for this
export; Quarto runs the cells it renders.  Read at each save."
  :type 'boolean
  :safe #'booleanp
  :group 'helheim-org-quarto)

;;; Declarations

(defvar org-export-current-backend)
(defvar compilation-arguments)
(declare-function org-export-derived-backend-p "ox")
(declare-function org-export-output-file-name "ox")
(declare-function org-quarto-export-to-qmd "ox-quarto")
(declare-function org-quarto-export-as-qmd "ox-quarto")
(declare-function org-quarto-export-to-qmd-and-preview "ox-quarto")
(declare-function org-quarto-export-to-qmd-and-preview-html "ox-quarto")
(declare-function org-quarto-export-to-qmd-and-render "ox-quarto")

(defconst +org-quarto-preview-buffer "*quarto-preview*"
  "Buffer of ox-quarto's `quarto preview' process.")

(defvar +org-quarto-saving nil
  "Non-nil while the export on save runs.")

(defun +org-quarto-backend-p (&optional backend)
  "Return non-nil when BACKEND, or the current export, is Quarto."
  (let ((backend (or backend (bound-and-true-p org-export-current-backend))))
    (and backend
         (featurep 'ox)
         (org-export-derived-backend-p backend 'quarto))))

;;; Babel during export

;;;###autoload
(defun +org-quarto-noweb-p-a (fn params context)
  "Expand noweb references in Quarto exports like on evaluation.
:around advice on `org-babel-noweb-p'.  See
`helheim-org-quarto-expand-noweb'."
  (funcall fn params
           (if (and (eq context :export)
                    helheim-org-quarto-expand-noweb
                    (+org-quarto-backend-p))
               :eval
             context)))

;;;###autoload
(defun +org-quarto-exp-results-a (fn &rest args)
  "Run no source block while exporting to Quarto or exporting on save.
:around advice on `org-babel-exp-results'.  See
`helheim-org-quarto-org-evaluates'."
  (unless (or +org-quarto-saving
              (and (not helheim-org-quarto-org-evaluates)
                   (+org-quarto-backend-p)))
    (apply fn args)))

;;; Filters

(defun +org-quarto-cell-language (lang)
  "Return the Quarto cell language of Org block language LANG."
  (let ((lang (if (and helheim-org-quarto-strip-jupyter-prefix
                       (string-prefix-p "jupyter-" lang))
                  (substring lang (length "jupyter-"))
                lang)))
    (or (cdr (assoc lang helheim-org-quarto-languages)) lang)))

;;;###autoload
(defun +org-quarto-src-block-filter (text backend _info)
  "Rename the language of an exported Quarto cell in TEXT.
On `org-export-filter-src-block-functions'; BACKEND must be Quarto."
  (if (and (+org-quarto-backend-p backend)
           (string-match "\\`\\([ \t\n]*```{\\)\\([^}\n]+\\)}" text))
      (let ((lang (match-string 2 text)))
        (replace-match (concat (match-string 1 text)
                               (+org-quarto-cell-language (downcase lang))
                               "}")
                       t t text))
    text))

(defun +org-quarto-yaml-top-keys (yaml)
  "Return the top-level keys of the YAML string, as strings."
  (let (keys (start 0))
    (while (string-match "^\\([^ \t\n#:][^:\n]*\\):" yaml start)
      (push (match-string 1 yaml) keys)
      (setq start (match-end 0)))
    (nreverse keys)))

(defun +org-quarto-yaml-blocks (yaml)
  "Split YAML into its top-level entries: a list of (KEY . TEXT)."
  (let ((lines (split-string yaml "\n" t)) blocks)
    (dolist (line lines)
      (if (string-match "\\`\\([^ \t#:][^:]*\\):" line)
          (push (cons (match-string 1 line) line) blocks)
        (when blocks
          (setcdr (car blocks) (concat (cdar blocks) "\n" line)))))
    (nreverse blocks)))

(defun +org-quarto-add-frontmatter (text)
  "Add `helheim-org-quarto-frontmatter-defaults' to the front matter of TEXT.
TEXT is a whole .qmd document; keys it already has are left alone."
  (if (and (stringp helheim-org-quarto-frontmatter-defaults)
           (string-match "\\`---\n\\(\\(?:.*\n\\)*?\\)---\n" text))
      (let* ((insert-at (- (match-end 0) (length "---\n")))
             (existing (+org-quarto-yaml-top-keys (match-string 1 text)))
             (added (cl-loop
                     for (key . block)
                     in (+org-quarto-yaml-blocks
                         helheim-org-quarto-frontmatter-defaults)
                     unless (member key existing)
                     concat (concat block "\n"))))
        (if (string-empty-p added)
            text
          (concat (substring text 0 insert-at) added
                  (substring text insert-at))))
    text))

;;;###autoload
(defun +org-quarto-final-output-filter (text backend _info)
  "Add the default front matter to an exported .qmd TEXT.
On `org-export-filter-final-output-functions'; BACKEND must be Quarto."
  (if (+org-quarto-backend-p backend)
      (+org-quarto-add-frontmatter text)
    text))

;;; Program check

(defun helheim-org-quarto-check-program ()
  "Signal a `user-error' that says what to do when quarto is missing."
  (unless (executable-find "quarto")
    (user-error "Quarto is not installed or not on PATH: install it \
\(https://quarto.org/docs/get-started/), then retry")))

;;; Export on save

(defun +org-quarto-qmd-file ()
  "Return the .qmd file this Org buffer exports to."
  (require 'ox)
  (expand-file-name (org-export-output-file-name ".qmd")))

(defun +org-quarto-previewing-p (qmd)
  "Return non-nil when a live `quarto preview' process shows QMD."
  (when-let* ((buffer (get-buffer +org-quarto-preview-buffer))
              (process (get-buffer-process buffer))
              ((process-live-p process))
              (command (car (buffer-local-value 'compilation-arguments
                                                buffer))))
    (and (stringp command)
         (or (string-search (shell-quote-argument qmd) command)
             (string-search qmd command)))))

(defun +org-quarto-export-on-save-h ()
  "Export this Org file to .qmd again while Quarto previews it.
See `helheim-org-quarto-export-on-save'.  On `after-save-hook'."
  (when (and helheim-org-quarto-export-on-save
             (derived-mode-p 'org-mode)
             (get-buffer +org-quarto-preview-buffer))
    (condition-case err
        (let ((qmd (+org-quarto-qmd-file)))
          (when (+org-quarto-previewing-p qmd)
            (let ((+org-quarto-saving t))
              (org-quarto-export-to-qmd))
            (message "Quarto: wrote %s; the preview re-renders"
                     (file-name-nondirectory qmd))))
      (error
       (message "helheim-org-quarto: export of %s on save failed: %s"
                (buffer-name) (error-message-string err))))))

;;;###autoload
(defun +org-quarto-export-on-save-setup-h ()
  "Re-export this Org buffer on save while it is previewed.
On `org-mode-hook'."
  (add-hook 'after-save-hook #'+org-quarto-export-on-save-h nil t))

;;; Commands

;;;###autoload
(defun helheim-org-quarto-preview ()
  "Export to .qmd and run `quarto preview' on it.
Saving the Org file then updates the preview
\(`helheim-org-quarto-export-on-save')."
  (interactive)
  (helheim-org-quarto-check-program)
  (require 'ox-quarto)
  (org-quarto-export-to-qmd-and-preview))

;;;###autoload
(defun helheim-org-quarto-preview-html ()
  "Export to .qmd and run `quarto preview --to html' on it."
  (interactive)
  (helheim-org-quarto-check-program)
  (require 'ox-quarto)
  (org-quarto-export-to-qmd-and-preview-html))

;;;###autoload
(defun helheim-org-quarto-render ()
  "Export to .qmd and run `quarto render' on it."
  (interactive)
  (helheim-org-quarto-check-program)
  (require 'ox-quarto)
  (org-quarto-export-to-qmd-and-render))

;;;###autoload
(defun helheim-org-quarto-export ()
  "Export this Org buffer to a .qmd file and return its name."
  (interactive)
  (require 'ox-quarto)
  (let ((file (org-quarto-export-to-qmd)))
    (message "Quarto: wrote %s" file)
    file))

;;;###autoload
(defun helheim-org-quarto-export-buffer ()
  "Export this Org buffer to Quarto Markdown in a buffer."
  (interactive)
  (require 'ox-quarto)
  (org-quarto-export-as-qmd))

;;;###autoload
(defun helheim-org-quarto-stop-preview ()
  "Stop the running `quarto preview'."
  (interactive)
  (let* ((buffer (get-buffer +org-quarto-preview-buffer))
         (process (and buffer (get-buffer-process buffer))))
    (if (and process (process-live-p process))
        (progn (interrupt-process process)
               (message "Quarto: preview stopped"))
      (message "Quarto: no preview is running"))))

;;;###autoload
(defun helheim-org-quarto-insert-header ()
  "Insert the keywords of a Quarto document at the top of the buffer.
The cache settings come from `helheim-org-quarto-frontmatter-defaults'
at export."
  (interactive)
  (save-excursion
    (goto-char (point-min))
    (insert "#+title: \n"
            "#+author: \n"
            "#+QUARTO_OPTIONS: format:html toc:true\n\n"))
  (goto-char (+ (point-min) (length "#+title: "))))

;;;###autoload (autoload 'helheim-org-quarto-menu "helheim-org-quarto-lib" nil t)
(transient-define-prefix helheim-org-quarto-menu ()
  "Menu of Quarto commands: export, preview and render."
  [["Preview"
    ("p" "preview" helheim-org-quarto-preview)
    ("h" "preview as HTML" helheim-org-quarto-preview-html)
    ("s" "stop preview" helheim-org-quarto-stop-preview)]
   ["Export"
    ("r" "render" helheim-org-quarto-render)
    ("f" "to .qmd file" helheim-org-quarto-export)
    ("b" "to buffer" helheim-org-quarto-export-buffer)]
   ["Document"
    ("i" "insert header" helheim-org-quarto-insert-header)]])

;;; .
(provide 'helheim-org-quarto-lib)
;;; helheim-org-quarto-lib.el ends here
