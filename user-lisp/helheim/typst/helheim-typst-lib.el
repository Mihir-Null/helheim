;;; helheim-typst-lib.el -*- lexical-binding: t -*-
;;; Code:

(require 'dash)
(require 'treesit)
(require 'transient)

(defvar eglot-server-programs)
(defvar typst-ts-lsp-download-path)
(declare-function typst-overlay-mode "typst-overlay")

;;; Math context

(defconst +typst--math-boundary-types '("math" "code" "content" "string" "comment"
                                           "raw_span" "raw_blck")
  "Node types that decide whether a position is in math.
Walking up from a position, the first of these that encloses it wins:
a `math' node means math, anything else means some other context
nested inside the equation (for example `$#text(\"a\")$').")

;;;###autoload
(defun +typst-in-math-p (&optional pos)
  "Return non-nil when POS is inside a Typst equation.
POS defaults to point. The delimiting `$' signs themselves count as
outside: point has to sit strictly between them.

Code, content and strings nested in an equation count as outside, so
`$#text(\"x1\")$' does not expand math snippets inside the string."
  (let ((pos (or pos (point))))
    (when (-some (lambda (parser) (eq (treesit-parser-language parser) 'typst))
                 (treesit-parser-list))
      (let ((node (treesit-node-at pos 'typst)))
        (while (and node
                    (not (and (member (treesit-node-type node)
                                      +typst--math-boundary-types)
                              (< (treesit-node-start node) pos)
                              (< pos (treesit-node-end node)))))
          (setq node (treesit-node-parent node)))
        (and node
             (equal (treesit-node-type node) "math"))))))

;;; Eglot

(defun +typst--eglot-entry-modes (entry)
  "Return the major modes an `eglot-server-programs' ENTRY applies to.
The car of ENTRY is a mode symbol, or a list whose elements are mode
symbols or (MODE :language-id ID) lists."
  (->> (ensure-list (car entry))
       (-map (lambda (m) (if (consp m) (car m) m)))))

(defun +typst-eglot-server-registered-p (mode)
  "Return non-nil when `eglot-server-programs' has an entry for MODE."
  (-some (lambda (entry)
           (memq mode (+typst--eglot-entry-modes entry)))
         eglot-server-programs))

;;;###autoload
(defun +typst-tinymist-program ()
  "Return the Tinymist program to run.
That is `tinymist' when it is on PATH, otherwise the binary that
`typst-ts-lsp-download-binary' fetched, if any."
  (or (and (executable-find "tinymist") "tinymist")
      (and (require 'typst-ts-lsp nil t)
           (file-executable-p typst-ts-lsp-download-path)
           typst-ts-lsp-download-path)
      "tinymist"))

(defun +typst-tinymist-contact (&rest _)
  "Return the Eglot contact for Tinymist, looked up at connect time."
  (list (+typst-tinymist-program)))

;;;###autoload
(defun +typst-register-tinymist ()
  "Point Eglot at Tinymist for `typst-ts-mode', unless an entry exists.
Eglot ships no Typst entry, so this adds one; an entry the user added
is left alone. Tinymist formats with typstyle by default, so
`eglot-format' works without further options."
  (unless (+typst-eglot-server-registered-p 'typst-ts-mode)
    (add-to-list 'eglot-server-programs
                 '((typst-ts-mode :language-id "typst")
                   . +typst-tinymist-contact))))

;;; Rendered math

;;;###autoload
(defun +typst-overlay-missing-requirement ()
  "Return a message naming what `typst-overlay-mode' lacks here, or nil.
typst-overlay needs SVG support, the `typst' program and the Typst
grammar, and signals a `user-error' when one is missing."
  (cond ((not (image-type-available-p 'svg))
         "this Emacs has no SVG support")
        ((not (executable-find "typst"))
         "the `typst' program is not on PATH")
        ((not (and (treesit-available-p)
                   (treesit-language-available-p 'typst)))
         "the Typst grammar is not built yet: open a .typ file, \
or M-x treesit-install-language-grammar RET typst")))

;;;###autoload
(defun +typst-overlay-maybe ()
  "Turn on `typst-overlay-mode' if its requirements are met.
Otherwise say what is missing. The `user-error' the mode would signal
instead would skip every function after this one on the mode hook.
Return non-nil when the mode is on."
  (if-let* ((missing (+typst-overlay-missing-requirement)))
      (progn (message "Rendered Typst math is off: %s" missing)
             nil)
    (typst-overlay-mode 1)
    (bound-and-true-p typst-overlay-mode)))

;;; Automatic subscripts

(defvar aas-transient-snippet-key)
(defvar aas-transient-snippet-condition-result)

(defun +typst--letter-p (char)
  "Return non-nil when CHAR is an ASCII letter."
  (and char
       (or (<= ?a char ?z)
           (<= ?A char ?Z))))

;;;###autoload
(defun +typst-auto-script-condition ()
  "Condition for the automatic subscript snippets.
A port of `+latex--auto-script-condition' to Typst, where a script of
more than one character is grouped with parentheses, not braces.

aas calls this with point *before* the trigger key. Return one of:

  `one-sub'      start a fresh subscript:   x    + 1 -> x_1
  `extended-sub' widen a bare script:       x_1  + 2 -> x_(12)
  `paren-sub'    append inside the group:   x_(12) + 3 -> x_(123)
                 (only a group of letters and digits)

or nil to leave the key alone.

A new subscript only starts after a *single* letter, so `alpha2' and
`abc1' are left untouched: in Typst math a run of letters is an
identifier, such as `alpha' or `sin'."
  (unless (or (bobp) (= (1- (point)) (point-min)))
    (let ((prev (char-before))
          (prev2 (char-before (1- (point)))))
      (cond ((and (memq prev2 '(?_ ?^))
                  (not (eq prev ?\())
                  (+typst-in-math-p))
             'extended-sub)
            ((and (eq prev ?\))
                  ;; Only a group of letters and digits, so `sum_(i=1)'
                  ;; or `x^(-1)' followed by a digit is left alone.
                  (looking-back "[_^]([[:alnum:]]+)" (line-beginning-position))
                  (+typst-in-math-p))
             'paren-sub)
            ((and (+typst--letter-p prev)
                  (not (+typst--letter-p prev2))
                  (not (memq prev2 '(?. ?#)))
                  (+typst-in-math-p))
             'one-sub)))))

;;;###autoload
(defun +typst-insert-script ()
  "Insert or extend a subscript, branching on the condition result.
The inserted text is the last character of `aas-transient-snippet-key',
so the digit triggers and the `ii'/`jj'/`nn'/`kk' triggers share this
one function."
  (interactive)
  (let ((s (substring aas-transient-snippet-key -1)))
    (pcase aas-transient-snippet-condition-result
      ('one-sub
       (insert "_" s))
      ('extended-sub ; point is right after the lone script char
       (backward-char)
       (insert "(")
       (forward-char)
       (insert s ")"))
      ('paren-sub ; point is right after the closing paren
       (backward-char)
       (insert s)
       (forward-char)))))

;;; Menu

;; The keys repeat the local-leader keys (", c", ", p", ...) of
;; hel-collection-typst-ts-mode, so the menu also teaches them.
;;;###autoload (autoload 'helheim-typst-menu "helheim-typst-lib" nil t)
(transient-define-prefix helheim-typst-menu ()
  "Menu of Typst commands: compile, preview and edit."
  [["Compile"
    ("c" "compile" typst-ts-compile)
    ("C" "compile and open" typst-ts-compile-and-preview)
    ("w" "watch" typst-ts-watch-mode)
    ("m" "set main file" typst-ts-main-file-ask)
    ("o" "open output" typst-ts-preview)]
   ["Preview"
    ("p" "live preview" typst-preview-mode)
    ("j" "jump to preview" typst-preview-send-position)
    ("M" "rendered math" typst-overlay-mode)]
   ["Edit"
    ("s" "insert symbol" typst-ts-editing-symbol-picker)
    ("l" "insert link" typst-ts-mc-insert-link)
    ("r" "renumber list" typst-ts-editing-item-list-renumber)
    ("g" "open thing at point" typst-ts-mc-open-at-point)
    ("'" "edit block in its mode" typst-ts-edit-indirect)]]
  (interactive)
  ;; Transient refuses to open a menu that names an undefined command.
  (require 'typst-ts-mode)
  (require 'typst-preview nil t)
  (require 'typst-overlay nil t)
  (transient-setup 'helheim-typst-menu))

;;; .
(provide 'helheim-typst '(lib))
;;; helheim-typst-lib.el ends here
