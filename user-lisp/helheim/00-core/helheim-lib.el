;;; helheim-lib.el                                    -*- lexical-binding: t -*-

;;; Commentary:
;;
;; Functions and commands shared by the Helheim modules.
;; Depends on `dash' only, so it can be loaded (and tested) early.
;;
;;; Code:

(eval-when-compile (require 'cl-macs))
(require 'dash)

(defvar hel-state)
(defvar treesit-language-source-alist)
(declare-function global-hl-line-unhighlight "hl-line")
(declare-function savehist-printable "savehist")
(declare-function lsp-deferred "ext:lsp-mode")

;;; Commands

(defvar user-lisp-directory)

(defun helheim-regenerate-autoloads (&optional force)
  "Rescan `user-lisp-directory' for autoload cookies and regenerate autoloads file.
Only files changed since the last scan are read. The whole file is
regenerated when FORCE is non-nil (interactively, with a prefix argument)
or when it still has autoloads of a file that was deleted or renamed:
those would otherwise stay in it for ever and point nowhere."
  (interactive "P")
  (let ((file (expand-file-name ".user-lisp-autoloads.el" user-lisp-directory)))
    (when (and (file-exists-p file)
               (or force (helheim--autoloads-stale-p file)))
      (delete-file file))
    (loaddefs-generate (cons user-lisp-directory
                             (-filter #'file-directory-p
                                      (directory-files-recursively
                                       user-lisp-directory "" t)))
                       file)
    ;; early-init.el loaded the file as it was before this scan: load the
    ;; new one, so autoloads added since then work in this session too.
    (load file nil t)))

(defun helheim--autoloads-stale-p (file)
  "Return non-nil if the autoloads FILE names a source file that is gone."
  (with-temp-buffer
    (insert-file-contents file)
    (let ((directory (file-name-directory file))
          stale)
      (while (and (not stale)
                  (re-search-forward "^;;; Generated autoloads from \\(.+\\)$"
                                     nil t))
        (unless (file-exists-p (expand-file-name (match-string 1) directory))
          (setq stale t)))
      stale)))

;;; Color themes customization
;;
;; Just load the theme you want with `load-theme' function. Thats all. You may
;; use it interactively: press ":" (Hel) or "M-x" (Emacs) and type `load-theme'.
;;
;; If you want to customize particular theme use `helheim-theme-set-faces'.
;; You may enable you customizations imediatly without restarting Emacs place
;; the cursor right after the closing bracket and evaluate the form with
;; ",ee" (Hel) or "C-x C-e" (Emacs).

(defcustom helheim-single-theme t
  "Whether `load-theme' first disables the themes that are enabled.
With the default, t, loading a theme replaces the current one, so faces
of the old theme do not show through. Set it to nil to stack themes the
way stock Emacs does, for example to put a small theme of overrides on
top of the main one."
  :type 'boolean
  :group 'helheim)

(define-advice load-theme (:before (_theme &optional _no-confirm no-enable) helheim)
  "Disable all enabled themes before enabling a new one.
Does nothing when `load-theme' is called with NO-ENABLE (the theme is only
loaded, not applied) or when `helheim-single-theme' is nil."
  (when (and helheim-single-theme
             (not no-enable))
    (-each custom-enabled-themes #'disable-theme)))

(add-hook 'enable-theme-functions 'helheim-apply-theme-faces -90)
(add-hook 'enable-theme-functions 'helheim-refontify-buffers 90)

(defun helheim-apply-theme-faces (theme)
  "Apply helheim face overrides for THEME on top of its own faces."
  (when-let* ((faces (alist-get theme helheim-themes-faces))
              ((custom-theme-p theme)))
    (apply #'custom-theme-set-faces theme faces)))

(defun helheim-refontify-buffers (&rest _)
  "Mark every font-locked buffer for refontification."
  (-each (buffer-list)
    (lambda (buffer)
      (with-current-buffer buffer
        (when font-lock-mode
          (font-lock-flush))))))

;; Startup colors: early-init.el creates the first frame in the colors
;; saved in `helheim-startup-colors-file'.  This is the function that saves
;; them.  It is not on any hook by default:
;;
;;   (add-hook 'enable-theme-functions #'helheim-save-startup-colors)

(defvar helheim-startup-colors-file)    ; early-init.el

(defun helheim-save-startup-colors (&rest _)
  "Save the colors of the default face for the first frame of the next start.
They go to `helheim-startup-colors-file', which early-init.el reads.
Meant for `enable-theme-functions', before the first `load-theme' in
init.el.  Does nothing when that variable is nil or unbound, and in a
terminal or a daemon without frames: only a graphical frame knows the
real colors."
  (when-let* ((file (bound-and-true-p helheim-startup-colors-file))
              ((display-graphic-p))
              (background (face-background 'default nil t))
              (foreground (face-foreground 'default nil t))
              ((stringp background))
              ((stringp foreground)))
    (with-temp-file file
      (prin1 (list :background background :foreground foreground)
             (current-buffer)))))

(defvar helheim-themes-faces nil
  "Per theme faces overrides made by `helheim-theme-set-faces'.
Alist of the form:

  ((theme1 . ((face1 . specs)
              (face2 . specs)))
   (theme2 . ((face1 . specs)
              (face2 . specs))))")

(defun helheim-theme-set-faces (theme &rest specs)
  "Register face attribute overrides for THEME.

Each element of SPECS is a list (FACE :ATTR VALUE ...) naming a face
and its attribute plist — the same format `set-face-attribute' accepts.

If THEME is currently active changes takes effect immediatly.

\(fn THEME (FACE :ATTR VALUE ...) ...)"
  (declare (indent 1))
  (-each specs (-lambda ((face . spec))
                 (setf (->> helheim-themes-faces
                            (alist-get theme)
                            (alist-get face))
                       `(((t ,@spec))))))
  (when (memq theme custom-enabled-themes)
    (enable-theme theme)))

;;; Hooks and Advices

(when (< emacs-major-version 31)
  (defvar global-hl-line-buffers)
  (defun helheim-global-hl-line-highlight-a (orig-fun)
    (if (buffer-match-p global-hl-line-buffers (current-buffer))
        (funcall orig-fun)
      (global-hl-line-unhighlight))))

(defun helheim--global-hl-line-buffers-p (buffer)
  "Enable current line highlighting only in special modes that are in Hel Emacs
state, and temporary disable it when region is active."
  (with-current-buffer buffer
    (and (eq hel-state 'emacs)
         (not (use-region-p)))))

(defun helheim-make-hashed-backup-file-name-a (orig-fun file)
  "Make sure backup file names aren't too long.
Around advice for `make-backup-file-name-1'. When FILE is backed up into
an absolute directory of `backup-directory-alist', Emacs names the backup
after the whole path of FILE; replace that name with its SHA-1 hash."
  (let ((backup-file (funcall orig-fun file)))
    (if-let* ((backup-directory (cdr (--first (string-match-p (car it) file)
                                              backup-directory-alist)))
              ((file-name-absolute-p backup-directory)))
        (expand-file-name (sha1 (file-name-nondirectory backup-file))
                          (file-name-directory backup-file))
      ;; else
      backup-file)))

(defun helheim-create-missing-directories-h ()
  "Automatically create missing directories when creating new files."
  (unless (file-remote-p buffer-file-name)
    (let ((parent-directory (file-name-directory buffer-file-name)))
      (and (not (file-directory-p parent-directory))
           (y-or-n-p (format "Directory `%s' does not exist! Create it?"
                             parent-directory))
           (progn (make-directory parent-directory 'parents)
                  t)))))

(defun helheim-savehist-unpropertize-variables-h ()
  "Remove text properties from tracked variables to reduce savehist cache size."
  (setq kill-ring (->> kill-ring
                       (-filter #'stringp)
                       (-map #'substring-no-properties)))
  ;; modify in place
  (-each register-alist (-lambda ((cons-cell &as _register . val))
                          (when (stringp val)
                            (setcdr cons-cell (substring-no-properties val))))))

(defun helheim-savehist-remove-unprintable-registers-h ()
  "Remove unwriteable registers (e.g. containing window configurations).
Otherwise, `savehist' would discard `register-alist' entirely if we don't omit
the unwritable tidbits."
  ;; Save new value in the temp buffer savehist is running
  ;; `savehist-save-hook' in. We don't want to actually remove the
  ;; unserializable registers in the current session!
  (setq-local register-alist (-filter #'savehist-printable register-alist)))

(defun helheim-install-missing-treesit-grammars ()
  "Install all missing tree-sitter grammars."
  (interactive)
  (unless (treesit-available-p)
    (user-error "This Emacs build needs tree-sitter support to install grammars"))
  (require 'treesit)
  (when-let* ((missing (->> treesit-language-source-alist
                            (-map #'car)
                            delete-dups
                            (-remove #'treesit-language-available-p)))
              ((y-or-n-p
                (format "Install %d missing tree-sitter grammar(s)?\n"
                        (length missing)))))
    (let (failed)
      (-each missing (lambda (language)
                       (condition-case err
                           (progn
                             (treesit-install-language-grammar language)
                             ;; The installer can warn and return after a build failure.
                             (unless (treesit-language-available-p language)
                               (push (cons language "grammar could not be loaded; see *Warnings*")
                                     failed)))
                         (error
                          (push (cons language (error-message-string err))
                                failed)))))
      (when failed
        (let ((msg (concat (format "Failed to install %d tree-sitter grammar(s):\n"
                                   (length failed))
                           (->> (nreverse failed)
                                (-map (-lambda ((language . message))
                                        (format "  %s: %s" language message)))
                                (-interpose "\n")
                                (apply #'concat)))))
          (display-warning 'helheim msg :error))))))

(defun helheim-lsp ()
  "Start the configured language client for a file-visiting buffer.
Language modes also run in Org source editors and temporary buffers."
  (when buffer-file-name
    (cond ((featurep 'helheim-eglot)
           ;; `helheim-eglot-ensure' reports a missing server program
           ;; once instead of for every file.
           (if (fboundp 'helheim-eglot-ensure)
               (helheim-eglot-ensure)
             (eglot-ensure)))
          ((featurep 'helheim-lsp-mode)
           (lsp-deferred)))))

;;; File reference

(defun +file-reference ()
  "Return a `path:line' reference to the selected lines."
  (let* ((file (or (+buffer-file-name)
                   (user-error "Buffer is not visiting a file")))
         (path (abbreviate-file-name file)))
    (if (not (use-region-p))
        path
      (let ((first-line (line-number-at-pos (region-beginning) t))
            ;; A line selection ends at the beginning of the line that follows
            ;; the last selected line — Emacs needs that to highlight a line to
            ;; its full width.  That trailing line is not part of the selection
            ;; and must not be counted.
            (last-line (save-excursion
                         (goto-char (region-end))
                         (if (bolp)
                             (1- (line-number-at-pos nil t))
                           (line-number-at-pos nil t)))))
        (if (<= last-line first-line)
            (format "%s:%d" path first-line)
          (format "%s:%d-%d" path first-line last-line))))))

(defun +copy-file-reference ()
  "Copy a `path:line' reference to the selected lines into `kill-ring'."
  (interactive)
  (let ((reference (+file-reference)))
    (kill-new reference)
    (message "%s" reference)))

(defun +copy-code-with-reference ()
  "Copy the selected lines as a markdown code block under a `path:line' reference."
  (interactive)
  (unless (use-region-p)
    (user-error "No selection"))
  (let ((reference (+file-reference))
        (language (->> (symbol-name major-mode)
                       (string-remove-suffix "-mode")
                       (string-remove-suffix "-ts")))
        (code (-> (buffer-substring-no-properties (region-beginning)
                                                  (region-end))
                  (string-trim-right))))
    (kill-new (format "%s\n```%s\n%s\n```" reference language code))
    (message "%s" reference)))

;;; Window managment

(defun +display-buffer-based-on-window-count (buffer alist)
  "Display BUFFER based on the windows count.

  1 or 2    -> open in another window
  3 or more -> open in the current window

ALIST is the usual `display-buffer' action alist."
  (if (length< (window-list nil 'no-minibuffer) 3)
      (display-buffer-pop-up-window buffer alist)
    (display-buffer-same-window buffer alist)))

(defcustom helheim-posframe-padding 20
  "Gap, in pixels, between a posframe and the corner of its window.
Used by `+posframe-poshandler-window-bottom-right-corner-with-padding',
which positions the which-key popup. On a text terminal, where positions
are counted in character cells, the gap is at most one cell."
  :type 'natnum
  :group 'helheim)

(defun +posframe-poshandler-window-bottom-right-corner-with-padding (info)
  "Posframe's position handler: bottom right corner of the window.
The posframe is kept `helheim-posframe-padding' away from the corner.
The structure of INFO can be found in docstring of `posframe-show'."
  (let* ((padding (if (display-graphic-p)
                      helheim-posframe-padding
                    (min 1 helheim-posframe-padding)))
         (window-left      (plist-get info :parent-window-left))
         (window-top       (plist-get info :parent-window-top))
         (window-width     (plist-get info :parent-window-width))
         (window-height    (plist-get info :parent-window-height))
         (posframe-width   (plist-get info :posframe-width))
         (posframe-height  (plist-get info :posframe-height))
         (mode-line-height (plist-get info :mode-line-height)))
    (cons (- (+ window-left window-width)
             posframe-width padding)
          (- (+ window-top window-height)
             mode-line-height posframe-height padding))))

;;; Utils

(defun helheim-ensure-option-value (variable default)
  "Give the user option VARIABLE a value before its library is loaded.
For a module that reads an option of a library at load time, when the
library may not be loaded yet.  Do nothing when VARIABLE has a value.
Otherwise set it to the value saved with Customize, if there is one,
else to DEFAULT, which should be the library's own default.  Return the
value.

A plain (defvar VARIABLE DEFAULT) would not do: the library's
`defcustom' keeps a value that is already there, so a value saved with
Customize would be lost."
  (unless (default-boundp variable)
    (set-default-toplevel-value
     variable
     (if-let* ((saved (get variable 'saved-value)))
         (condition-case nil
             (eval (car saved) t)
           (error default))
       default)))
  (default-value variable))

(defun +hook-values (hook)
  "Return list with all local and global elements of the HOOK.
HOOK should be a symbol."
  (if (local-variable-p hook)
      (append (->> (buffer-local-value hook (current-buffer))
                   (-remove-item t))
              (ensure-list (default-value hook)))
    ;; else
    (ensure-list (symbol-value hook))))

(defun +buffer-file-name (&optional buffer)
  "Return the file name of a file-visiting buffer, the directory of a Dired
buffer, or nil otherwise.

No argument or nil as argument means use the current buffer."
  (with-current-buffer (or buffer (current-buffer))
    (or (buffer-file-name)
        ;; Dired buffer
        (if-let* ((directory (pcase (bound-and-true-p dired-directory)
                               ((pred stringp) dired-directory)
                               (`(,dir . ,_) dir))))
            (expand-file-name directory))
        ;; Indirect buffer
        (if (buffer-base-buffer)
            list-buffers-directory))))

;;; .
(provide 'helheim-lib)
;;; helheim-lib.el ends here
