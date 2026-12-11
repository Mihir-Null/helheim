;;; helheim-latex.el              -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Fast LaTeX-math entry for Org notes (math study). This follows what
;; Karthink calls the "moderate" stack:
;;
;;   CDLaTeX   — the workhorse. Insertion triggered by a key:
;;               `a -> \alpha, '^ -> \hat{}, auto-braced after _ or ^, and
;;               equ<TAB> -> environment. (Modifier keys are ^ for hat,
;;               - for bar, > for vec, b for mathbf, and so on — see
;;               `cdlatex-math-modify-alist-comb'. There is no 'h.)
;;   aas       — a small, curated set of snippets that expand automatically
;;               as you type, gated on `+latex-in-math-p' so they only
;;               trigger inside math (// -> \frac, sr -> ^2, -> -> \to,
;;               ...), plus two context-sensitive behaviours ported from
;;               `laas': automatic subscripts (x 1 -> x_1, then 2 ->
;;               x_{12}) and wrapping fractions (x^2// -> \frac{x^2}{}).
;;   math-delimiters — `$' inserts or toggles between \( \) and \[ \]
;;   lazytab   — amsmath matrix / array entry via orgtbl syntax
;;               (provisional in Org; see the note below).
;;
;; Live preview is set up in the "Live preview" section below, for the Org
;; that is loaded: Org 10 has its own auto-toggling `org-latex-preview-mode';
;; Org 9 needs `org-fragtog'. The process, the scale and the TikZ preamble
;; are user options of the `helheim-latex' group.
;;
;;; Code:

(defgroup helheim-latex nil
  "Fast LaTeX math entry and previews in Org buffers."
  :group 'helheim
  :prefix "helheim-latex-")

;;;; texmathp (via AUCTeX)

;; Org's `org-cdlatex-mode' calls (org-require-package 'texmathp "Auctex") and
;; signals a `user-error' when texmathp is missing. This aborts `org-mode-hook',
;; taking every hook after it down with it. CDLaTeX degrades gracefully on its
;; own (it falls back to `cdlatex--texmathp' = `ignore'), but Org does not
;; tolerate texmathp's absence, so AUCTeX is a hard dependency here.
(setup auctex
  (:install t)
  ;; Load texmathp EAGERLY, and before cdlatex, because cdlatex resolves its
  ;; math predicate only once, at load time.
  (:require texmathp)
  ;; Just in case cdlatex still wins the race, re-point the alias afterward.
  (with-eval-after-load 'cdlatex
    (when (and (fboundp 'texmathp)
               (eq (symbol-function 'cdlatex--texmathp) #'ignore))
      (defalias 'cdlatex--texmathp #'texmathp))))

;;;; CDLaTeX

(setup cdlatex
  (:install t)
  (:setopt cdlatex-auto-help-delay 0.5)
  (:hook org-mode-hook turn-on-org-cdlatex))

(setup corfu
  (add-hook '+corfu-inhibit-auto-functions #'+latex-inhibit-corfu-auto-p)
  (:after-load
    (:keymap corfu-map
      (:bind
        "<tab>" `( menu-item "Next candidate, or expand a CDLaTeX keyword"
                   corfu-next :filter ,(lambda (cmd)
                                         (if (+latex-cdlatex-keyword-before-point)
                                             #'cdlatex-tab
                                           cmd)))))))

;;;; Auto-expanding snippets (curated, math-context-gated)

;; Another module may install aas too. Elpaca keeps one body per package,
;; so the package is ordered once, by whichever module loads first, and
;; its configuration is a form of its own.
(setup aas
  (:when (not (helheim-setup-package-queued-p 'aas)))
  (:install t))

(setup aas
  (:hook org-mode-hook aas-activate-for-major-mode)
  (:after-load
    ;; Only the multi-character expansions that CDLaTeX does not already
    ;; cover with a single keypress. All gated on being inside math, so they
    ;; never fire in prose. Prune to taste.
    (aas-set-snippets 'org-mode
      :cond #'+latex-in-math-p
      "//"  #'+latex-frac
      "sr"  "^{2}"
      "cb"  "^{3}"
      "ooo" "\\infty"
      "..." "\\dots"
      "->"  "\\to"
      "|->" "\\mapsto"
      "!="  "\\neq"
      "=="  "\\equiv"
      ">="  "\\geq"
      "<="  "\\leq"
      "EE"  "\\exists"
      "AA"  "\\forall"
      "inn" "\\in"
      "notin" "\\notin"

      ;; Sized delimiters. Doubled, like `//', so a single `(' still stays a
      ;; plain paren. `<<' is left out -- it is more often wanted as \ll.
      "((" #'+latex-insert-delimiters
      "[[" #'+latex-insert-delimiters
      "{{" #'+latex-insert-delimiters
      "||" #'+latex-insert-delimiters

      ;; Automatic subscripts. Note the different condition: these expand
      ;; only where a script makes sense, and that same condition also tells
      ;; the expander whether to open, widen, or extend the script.
      ;;
      ;; Add index arithmetic here if you want it, e.g. "np1" "_{n+1}".
      :cond #'+latex--auto-script-condition
      "0"  #'+latex-insert-script
      "1"  #'+latex-insert-script
      "2"  #'+latex-insert-script
      "3"  #'+latex-insert-script
      "4"  #'+latex-insert-script
      "5"  #'+latex-insert-script
      "6"  #'+latex-insert-script
      "7"  #'+latex-insert-script
      "8"  #'+latex-insert-script
      "9"  #'+latex-insert-script
      "ii" #'+latex-insert-script
      "jj" #'+latex-insert-script
      "nn" #'+latex-insert-script
      "kk" #'+latex-insert-script)))

;;;; math-delimiters — smart `$'

(setup math-delimiters
  (:install math-delimiters :host github :repo "oantolin/math-delimiters")
  (:require t)
  (:setopt cdlatex-use-dollar-to-ensure-math nil
           math-delimiters-inline  '("\\(" . "\\)")
           math-delimiters-display '("\\[" . "\\]")
           math-delimiters-compressed-display-math nil))

(define-advice math-delimiters-insert (:after (&rest _) org-fragtog-fix)
  "Keep `org-fragtog' from moving point."
  (when (bound-and-true-p org-fragtog-mode)
    (setq org-fragtog--prev-point (point))))

;;;; lazytab — matrix / array entry

;; lazytab is undocumented and built primarily for LaTeX-mode buffers,
;; where orgtbl-mode provides the tabular entry surface. In Org it hooks
;; into `cdlatex-tab' and adds matrix templates to `cdlatex-command-alist'.
;; Insert a matrix with `+latex-insert-matrix' or by typing e.g. `bmat' and
;; invoking `cdlatex-tab'.
(setup lazytab
  (:install lazytab :host github :repo "karthink/lazytab")
  (:after cdlatex)
  (:require t)
  (:hook org-mode-hook lazytab-mode)
  (:after-load
    (setq cdlatex-command-alist
          (-cons* '("smat" "Insert smallmatrix env"
                    "\\left(\\begin{smallmatrix} ? \\end{smallmatrix}\\right)"
                    lazytab-position-cursor-and-edit nil nil t)
                  '("bmat" "Insert bmatrix env"
                    "\\begin{bmatrix} ? \\end{bmatrix}"
                    lazytab-position-cursor-and-edit nil nil t)
                  '("pmat" "Insert pmatrix env"
                    "\\begin{pmatrix} ? \\end{pmatrix}"
                    lazytab-position-cursor-and-edit nil nil t)
                  '("mat" "Insert matrix env"
                    "\\begin{matrix} ? \\end{matrix}"
                    lazytab-position-cursor-and-edit nil nil t)
                  cdlatex-command-alist))))

(defun +latex-insert-matrix ()
  "Insert a bmatrix template and start lazytab's orgtbl entry."
  (interactive)
  (insert "bmat")
  (cdlatex-tab))

;;;; Live preview

(defcustom helheim-latex-preview-process nil
  "The process that turns LaTeX fragments into preview images.
A key of `org-latex-preview-process-alist' (Org 10) or of
`org-preview-latex-process-alist' (Org 9), such as `dvisvgm' or
`dvipng'.

nil lets the module choose: on Org 9 `xelatex' (xdv converted to SVG);
on Org 10 Org's own default, which is `dvisvgm' when that program is
installed. Org 10 has no `xelatex' process: there the compiler is
`org-latex-compiler'.

Read when the module sets up previews, after Org is loaded: set it
before that. A value you give to Org's own option with `setopt' wins."
  :type '(choice (const :tag "Chosen by the module" nil)
                 (symbol :tag "Process"))
  :group 'helheim-latex)

(defcustom helheim-latex-preview-scale 1.1
  "Scaling factor of the preview images.
It becomes the :scale of `org-latex-preview-appearance-options' (Org 10)
or of `org-format-latex-options' (Org 9). nil leaves Org's value alone.

Read when the module sets up previews, after Org is loaded."
  :type '(choice (const :tag "Org's value" nil) number)
  :group 'helheim-latex)

(defcustom helheim-latex-preview-tikz t
  "Whether previews load TikZ and the libraries used for diagrams.
The lines are added to the header of preview documents only, not to
`org-latex-packages-alist': an exported document does not get them.

Read when the module sets up previews, after Org is loaded."
  :type 'boolean
  :group 'helheim-latex)

(defcustom helheim-latex-preview-at-startup t
  "Whether LaTeX fragments are previewed when an Org file is opened.
When non-nil, `org-startup-with-latex-preview' is turned on, but only if
the programs of the preview process are installed: without them every
Org file would open with an error."
  :type 'boolean
  :group 'helheim-latex)

(defconst helheim-latex--tikz-preamble
  (concat
   ;; The `\pgfsysdriver' override must stay ahead of `\usepackage{tikz}'.
   ;; Without it TikZ under XeTeX draws with pdf specials that dvisvgm
   ;; cannot read, and every line and arrowhead is silently dropped from
   ;; the preview.
   "\\ifdefined\\XeTeXrevision\\def\\pgfsysdriver{pgfsys-dvisvgm.def}\\fi\n"
   "\\usepackage{tikz}\n"
   "\\usetikzlibrary{arrows.meta,positioning,calc,decorations.pathreplacing,"
   "patterns,matrix,fit,backgrounds}")
  "LaTeX lines that load TikZ in preview documents.")

(defun helheim-latex--with-tikz (header)
  "Return the LaTeX HEADER followed by the TikZ lines, added only once."
  (if (string-search helheim-latex--tikz-preamble header)
      header
    (concat header "\n" helheim-latex--tikz-preamble)))

(defvar org-latex-preview-preamble)
(defvar org-latex-preview-appearance-options)
(defvar org-format-latex-header)
(defvar org-format-latex-options)

(defun helheim-latex--with-scale (options)
  "Return a copy of the plist OPTIONS with `helheim-latex-preview-scale'.
A copy, because `plist-put' changes the list in place and the list is
shared with the option's standard value."
  (plist-put (copy-sequence options) :scale helheim-latex-preview-scale))

(defun helheim-latex--org-10-p ()
  "Return non-nil if the loaded Org has the preview code of Org 10."
  (fboundp 'org-latex-preview-mode))

(defun helheim-latex--preview-programs-p ()
  "Return non-nil if the programs of the current preview process exist."
  (let* ((new (helheim-latex--org-10-p))
         (process (symbol-value (if new
                                    'org-latex-preview-process-default
                                  'org-preview-latex-default-process)))
         (alist (symbol-value (if new
                                  'org-latex-preview-process-alist
                                'org-preview-latex-process-alist)))
         (programs (plist-get (alist-get process alist) :programs)))
    (and programs
         (-all? #'executable-find programs))))

(defun helheim-latex-fragtog-h ()
  "Turn on `org-fragtog-mode' when the package is installed.
For `org-mode-hook' on Org 9."
  (when (fboundp 'org-fragtog-mode)
    (org-fragtog-mode)))

(defun helheim-latex-setup-preview ()
  "Set up LaTeX previews for the Org that is loaded.
Org 10: use its `org-latex-preview-mode' to toggle fragments. Org 9:
use `org-fragtog-mode', if that package is installed. The process and the scale are set with
`helheim-setopt', so a value the user gave to Org's option is kept. The
TikZ lines are appended to the header the user has, whatever it is."
  (if (helheim-latex--org-10-p)
      (progn
        (require 'org-latex-preview)
        (when helheim-latex-preview-process
          (helheim-setopt 'org-latex-preview-process-default
                          helheim-latex-preview-process))
        (when helheim-latex-preview-scale
          (helheim-setopt 'org-latex-preview-appearance-options
                          (helheim-latex--with-scale
                           org-latex-preview-appearance-options)))
        (when helheim-latex-preview-tikz
          (setq-default org-latex-preview-preamble
                        (helheim-latex--with-tikz org-latex-preview-preamble)))
        (add-hook 'org-mode-hook #'org-latex-preview-mode))
    ;; Org 9
    (helheim-setopt 'org-preview-latex-default-process
                    (or helheim-latex-preview-process 'xelatex))
    (when helheim-latex-preview-scale
      (helheim-setopt 'org-format-latex-options
                      (helheim-latex--with-scale org-format-latex-options)))
    (when helheim-latex-preview-tikz
      (setq-default org-format-latex-header
                    (helheim-latex--with-tikz org-format-latex-header)))
    (add-hook 'org-mode-hook #'helheim-latex-fragtog-h))
  (when (and helheim-latex-preview-at-startup
             (helheim-latex--preview-programs-p))
    (helheim-setopt 'org-startup-with-latex-preview t)))

;; org-fragtog is for Org 9 only, but which Org gets loaded is not known
;; when packages are queued, so it is installed by default. The preview
;; setup is a form of its own: with `org-fragtog' in
;; `helheim-disabled-packages' the previews of Org 10 still work.
(setup org-fragtog (:install t))

(setup org
  (:after-load (helheim-latex-setup-preview)))

;;;; Keys

(defvar-keymap helheim-latex-math-map
  :doc "LaTeX-math commands for Org buffers."
  :prefix 'helheim-latex-math-map
  "l"  '("latex environment" . cdlatex-environment)
  "m"  '("matrix" . +latex-insert-matrix)
  "$"  '("math delimiters" . math-delimiters-insert)
  "?"  'cdlatex-command-help
  ;; Sized delimiters: surround the selection, or the object before point.
  ;; An opening character puts each delimiter on a line of its own; a closing
  ;; one keeps the pair on one line. Outside math, ( and ) open inline math
  ;; and [ and ] open display math; there the fragment sets the layout.
  "("  '("block  ( )" . +latex-surround)
  ")"  '("inline ( )" . +latex-surround)
  "["  '("block  [ ]" . +latex-surround)
  "]"  '("inline [ ]" . +latex-surround)
  "{"  '("block  { }" . +latex-surround)
  "}"  '("inline { }" . +latex-surround)
  "<"  '("block  < >" . +latex-surround)
  ">"  '("inline < >" . +latex-surround)
  "|"  '("inline | |" . +latex-surround))

(setup org
  (:after-load
    (:keymap org-mode-map
      (:bind :state normal
        "m l" `("latex" . helheim-latex-math-map))
      (:bind :state insert
        "$" 'math-delimiters-insert))))

;;; .
(provide 'helheim-latex)
;;; helheim-latex.el ends here
