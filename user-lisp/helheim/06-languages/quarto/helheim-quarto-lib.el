;;; helheim-quarto-lib.el          -*- lexical-binding: t; -*-
;;; Commentary:
;;
;; Functions for helheim-quarto.el.
;;
;;; Code:

(require 'transient)

(defvar polymode-eval-region-function)
(defvar poly-markdown-yaml-metadata-innermode)
(defvar quarto-mode--preview-process)
(defvar quarto-poly-markdown-exporter)
(defvar polymode-exporter-output-file-format)
(defvar code-cells-eval-region-commands)
(declare-function code-cells-eval "code-cells")

;;;; Chunk buffers

;;;###autoload
(defun +polymode-chunk-buffer-p ()
  "Return non-nil in a polymode chunk buffer that visits a file.
A chunk's indirect buffer shares the file name of the whole document, so
nothing should treat it as a file of the chunk's language."
  (and buffer-file-name (buffer-base-buffer) t))

(defun +polymode-chunk-eval-function ()
  "Return the function code-cells would evaluate a region of this buffer with."
  (when (require 'code-cells nil t)
    (seq-some (pcase-lambda (`(,mode . ,fun))
                (when (or (and (boundp mode) (symbol-value mode))
                          (derived-mode-p mode))
                  fun))
              code-cells-eval-region-commands)))

(defun +polymode-chunk-eval (beg end &optional _msg)
  "Evaluate the region from BEG to END the way \", e\" does in a cell.
That is `code-cells-eval': a Jupyter kernel if this buffer is connected
to one, otherwise the mode's own REPL (the Python shell for Python)."
  (code-cells-eval beg end))

;;;###autoload
(defun +polymode-chunk-eval-setup-h ()
  "Let polymode evaluate this chunk buffer through `code-cells-eval'.
Only for a mode that `code-cells-eval-region-commands' knows and when the
mode did not set `polymode-eval-region-function' itself."
  (when (and (null polymode-eval-region-function)
             (+polymode-chunk-eval-function))
    (setq-local polymode-eval-region-function #'+polymode-chunk-eval)))

;;;; Front matter

;;;###autoload
(defun +poly-markdown-front-matter-mode-setup ()
  "Edit the YAML front matter in `yaml-ts-mode' or `yaml-mode'.
poly-markdown asks for `yaml-mode' only, and without it the front matter
stays in `markdown-mode'.  `yaml-ts-mode' needs its grammar."
  (when-let* ((mode (cond ((and (fboundp 'yaml-ts-mode)
                                (require 'treesit nil t)
                                (treesit-available-p)
                                (treesit-ready-p 'yaml t))
                           'yaml-ts-mode)
                          ((fboundp 'yaml-mode) 'yaml-mode))))
    (eieio-oset poly-markdown-yaml-metadata-innermode 'mode mode)))

;;;; Render

;;;###autoload
(defun +quarto-exporter-fix-input ()
  "Give quarto-mode's render command the file to render.
quarto-mode 0.0.3 runs \"quarto render --to=FORMAT --output=FILE\" without
the input file, so Quarto renders the whole directory as a project and
fails outside one.  Left alone once the command has the input (\"%i\")."
  (let ((specs (eieio-oref quarto-poly-markdown-exporter 'from)))
    (eieio-oset quarto-poly-markdown-exporter 'from
                (mapcar (lambda (spec)
                          (if (and (equal (car spec) "quarto")
                                   (not (string-search "%i" (nth 3 spec))))
                              (append (seq-take spec 3)
                                      (list "quarto render %i --to=%t --output=%o")
                                      (nthcdr 4 spec))
                            spec))
                        specs))))

;;;###autoload
(defun +quarto-output-name-h ()
  "Name rendered files like `quarto render' does: doc.html, not doc-exported.html."
  (setq-local polymode-exporter-output-file-format "%s"))

;;;; Preview

;;;###autoload
(defun helheim-quarto-stop-preview ()
  "Stop the `quarto preview' that `quarto-preview' started."
  (interactive)
  (if (process-live-p (bound-and-true-p quarto-mode--preview-process))
      (progn (delete-process quarto-mode--preview-process)
             (message "Quarto: preview stopped"))
    (message "Quarto: no preview is running")))

;;;; Menu

;;;###autoload (autoload 'helheim-quarto-menu "helheim-quarto-lib" nil t)
(transient-define-prefix helheim-quarto-menu ()
  "Menu of Quarto document commands: chunks, evaluation, preview."
  [["Chunks"
    ("n" "next" polymode-next-chunk :transient t)
    ("p" "previous" polymode-previous-chunk :transient t)
    ("m" "select" polymode-mark-or-extend-chunk)
    ("t" "narrow (toggle)" polymode-toggle-chunk-narrowing)]
   ["Evaluate"
    ("e" "chunk" polymode-eval-region-or-chunk)
    ("E" "buffer" polymode-eval-buffer)
    ("a" "above" polymode-eval-buffer-from-beg-to-point)
    ("b" "this and below" polymode-eval-buffer-from-point-to-end)]
   ["Quarto"
    ("P" "preview" quarto-preview)
    ("s" "stop preview" helheim-quarto-stop-preview)
    ("r" "render" polymode-export)
    ("R" "render as ..." polymode-set-exporter)]])

;;; .
(provide 'helheim-quarto-lib)
;;; helheim-quarto-lib.el ends here
