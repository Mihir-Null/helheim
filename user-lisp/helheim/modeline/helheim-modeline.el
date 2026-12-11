;;; helheim-modeline              -*- lexical-binding: t; no-byte-compile: t -*-

(defgroup helheim-modeline nil
  "Helheim's mode line."
  :group 'helheim
  :prefix "helheim-modeline-")

(setup doom-modeline
  (:install t)
  ;; Varables should be set before package is loaded.
  (:setopt doom-modeline-buffer-file-name-style 'relative-from-project ;; 'auto
           doom-modeline-major-mode-icon nil
           doom-modeline-position-column-line-format '("%c:%l")
           doom-modeline-total-line-number nil
           ;; Right segment
           doom-modeline-project-name nil
           doom-modeline-minor-modes t
           ;; Only show file encoding if it's non-UTF-8 and different line
           ;; endings than the current OSes preference
           doom-modeline-buffer-encoding 'nondefault
           ;; Error | Warning | Note
           doom-modeline-check-icon t
           doom-modeline-check 'auto ;; 'simple
           ;; Word count and in which major modes to display it.
           doom-modeline-enable-word-count t
           doom-modeline-continuous-word-count-modes '(markdown-mode gfm-mode)
           ;; Display the GitHub notifications. Requires `ghub' package.
           doom-modeline-github nil
           ;; Gnus notifications.
           doom-modeline-gnus t
           doom-modeline-gnus-timer 15
           doom-modeline-gnus-excluded-groups nil) ; '("dummy.group")
  (:require t)
  ;; Don't show tab number in modeline.
  (doom-modeline-remove-segment 'workspace-name 'all)
  ;; Hel puts its state tag into the default `mode-line-format', which
  ;; doom-modeline replaces, and doom's `modals' segment doesn't know Hel.
  (doom-modeline-def-segment hel-state
    "Hel state tag, e.g. \" NORMAL\"."
    (when (bound-and-true-p hel-local-mode)
      (hel-state-mode-line-tag)))
  (doom-modeline-add-segment 'hel-state 'modals :before 'all)
  (doom-modeline-mode))

;;; Font

(defun helheim-modeline-apply-font (&rest _)
  "Give the faces in `helheim-modeline-font-faces' the `helheim-modeline-font'.
Do nothing when that option is nil or the selected frame is not
graphical: a terminal has one font, and a daemon has no font to offer
before its first graphical frame exists.  The module calls this function
when it is loaded, when a client frame is created and when a theme is
enabled, because a theme resets the faces."
  (when (and helheim-modeline-font (display-graphic-p))
    (when-let* ((font (if (eq helheim-modeline-font 'fixed-pitch)
                          (face-font 'fixed-pitch)
                        helheim-modeline-font)))
      (dolist (face helheim-modeline-font-faces)
        (when (facep face)
          (set-face-font face font))))))

(defcustom helheim-modeline-font-faces '(mode-line
                                         mode-line-active
                                         mode-line-inactive
                                         header-line
                                         header-line-inactive)
  "Faces that get `helheim-modeline-font'.
Faces that this Emacs does not have are skipped."
  :type '(repeat face)
  :group 'helheim-modeline)

(defcustom helheim-modeline-font 'fixed-pitch
  "Font of the mode line and the header line on graphical frames.
- nil: leave the faces alone.  Choose this if you style the `mode-line'
  face yourself, for example with (:inherit variable-pitch).
- The symbol `fixed-pitch': the font of the `fixed-pitch' face.
- A string: a font name such as \"Noto Sans-13\" or a family name.
- A font spec, as (font-spec :family \"Noto Sans\" :size 13.9) returns.

An explicit font beats what a face inherits, so any non-nil value
overrides an :inherit on these faces.  Set the option before the module
is loaded.  Setting it later with `setopt' or Customize applies a new
font at once, but nil does not take a font away again in the running
session."
  :type '(choice (const :tag "Leave the faces alone" nil)
                 (const :tag "Font of the fixed-pitch face" fixed-pitch)
                 (string :tag "Font or family name")
                 (sexp :tag "Font spec"))
  :set (lambda (symbol value)
         (set-default-toplevel-value symbol value)
         (helheim-modeline-apply-font))
  :group 'helheim-modeline)

(add-hook 'server-after-make-frame-hook #'helheim-modeline-apply-font)
(add-hook 'enable-theme-functions #'helheim-modeline-apply-font)

;;; .
(provide 'helheim-modeline)
;;; helheim-modeline.el ends here
