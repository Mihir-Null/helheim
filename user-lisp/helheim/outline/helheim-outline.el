;;; helheim-outline.el            -*- lexical-binding: t; no-byte-compile: t -*-
;;; Customization

(defgroup helheim-outline nil
  "Helheim's outline configuration."
  :group 'helheim
  :prefix "helheim-outline-")

(defun helheim-outline--mode-hook (mode)
  "Return the hook variable of major MODE."
  (intern (format "%s-hook" mode)))

(defun helheim-outline--enable ()
  "Put `outli-mode' on the hooks of `helheim-outline-modes'.
Do nothing until the outli package is installed."
  (when (fboundp 'outli-mode)
    (dolist (mode helheim-outline-modes)
      (add-hook (helheim-outline--mode-hook mode) #'outli-mode))))

(defcustom helheim-outline-modes '(emacs-lisp-mode)
  "Major modes in which `outli-mode' is turned on.
`outli-mode' makes comment lines such as \";;; Title\" and \";;;; Sub\"
headings that you can fold and move over.  It uses the comment syntax
of the mode, so it works in most programming modes; see
`outli-heading-config' for the style of the headings in each mode.

Buffers that are already open keep their state.  Set the option with
`setopt' or Customize so that the hooks follow."
  :type '(repeat (symbol :tag "Major mode"))
  :set (lambda (symbol modes)
         (when (boundp symbol)
           (dolist (mode (symbol-value symbol))
             (remove-hook (helheim-outline--mode-hook mode) #'outli-mode)))
         (set-default-toplevel-value symbol modes)
         (helheim-outline--enable))
  :group 'helheim-outline)

;;; Config

(setup outline
  (:install outli :host github :repo "jdtsmith/outli")
  (:blackout outline-mode
             outline-minor-mode)
  ;; Here and not at top level: the hooks must not run `outli-mode' before
  ;; the package manager has installed it.
  (helheim-outline--enable))

(with-eval-after-load 'consult-imenu
  (cl-pushnew '(?h "Headings" font-lock-comment-face)
              (-> consult-imenu-config
                  (map-elt 'emacs-lisp-mode)
                  (map-elt :types))
              :test #'equal))

;;; .
(provide 'helheim-outline)
;;; helheim-outline.el ends here
