;;; helheim-org.el                -*- lexical-binding: t; no-byte-compile: t -*-
;;; Customization

(defgroup helheim-org nil
  "Helheim's Org mode configuration."
  :group 'helheim
  :prefix "helheim-org-")

;;; Config

;; Org may not be loaded yet. Its own default, unless the init file or
;; Customize has set the option.
(defvar org-directory)
(helheim-ensure-option-value 'org-directory "~/org")

;; Org is installed from its development branch: helheim-latex, and other
;; modules that preview math, use the preview code of Org 10. To pin it to
;; a commit, or to change the recipe in any other way, add an `org' entry
;; to `helheim-package-recipes' before this file is loaded (see README).
(setup org
  (:install t)
  (:setopt org-insert-heading-respect-content nil
           org-M-RET-may-split-line '((default . t)
                                      (item . nil))
           org-return-follows-link t
           org-special-ctrl-a/e t
           org-pretty-entities t
           org-edit-keep-region t
           org-preview-latex-image-directory (expand-file-name "ltximg/" user-emacs-directory)
           org-latex-mathml-directory (expand-file-name "ltxmathml/" user-emacs-directory)
           ;; Make `org-goto' (C-c C-j) command usable. But actually
           ;; `consult-org-heading' (gp) provides the same interface but better.
           org-goto-interface 'outline-path-completion
           org-outline-path-complete-in-steps nil
           org-cycle-emulate-tab nil) ; don't insert TAB in non-insert state
  (:require helheim-org-keys)
  (:after-load
    ;; The lines below work around load-order gaps of Org's development
    ;; branch. They do no harm on a released Org.
    ;;
    ;; Org's folding code (`org-cycle-hide-archived-subtrees', on the
    ;; default `org-cycle-hook') reads `org-archive-tag', which only
    ;; org-archive.el defines, and nothing loads that first.
    (require 'org-archive)
    ;; org-mode.el puts `org-check-running-clock' on `kill-buffer-hook',
    ;; but only org-clock.el defines it: killing an Org buffer before
    ;; org-clock is loaded signals void-function.
    (autoload 'org-check-running-clock "org-clock")
    ;; `org-info-find-node' ("C-c C-x I", and a suffix of Casual's agenda
    ;; menu on "?") moved to org-misc.el without an autoload cookie. A
    ;; Transient menu does not open when one of its suffixes is undefined.
    (unless (fboundp 'org-info-find-node)
      (autoload 'org-info-find-node "org-misc" nil t))
    (load "helheim-org-lib" nil t)))

;; Casual (Agenda menu on "?") is installed by helheim-core: a second
;; `:install' makes Elpaca signal "Duplicate item ID queued".

(setup ol
  (:after-load
    ;; Open org links in the same window. Use "C-c &" to back to the link.
    (setf (alist-get 'file org-link-frame-setup) #'find-file)))

(setup org-indent
  (:blackout t))

(setup hel-org
  (:install hel-org :host github :repo "helheim-emacs/hel-org")
  (:after org)
  (:require t))

(setup ox-html
  (:setopt org-html-prefer-user-labels t))

(setup org-eldoc
  (:install org-contrib)
  (:after org)
  (:require t)
  (:setopt org-eldoc-breadcrumb-separator " → ")
  (:after-load
    ;; Show target for link at point.
    (if (<= 31 emacs-major-version)
        (add-hook 'org-mode-hook
                  (defun helheim-org-show-link-target-h ()
                    "Show the target for link at point in echo area."
                    ;; See `eldoc-help-at-pt'
                    (add-hook 'eldoc-documentation-functions
                              #'eldoc-show-help-at-pt 90 t)))
      ;; Emacs version < 31
      (define-advice org-eldoc-documentation-function (:before-until (&rest _) helheim)
        "Display link target in echo area when cursor/mouse is over it."
        (if-let* ((url (thing-at-point 'url t)))
            (format "LINK: %s" url))))
    ;; HACK Fix #2972: infinite recursion when eldoc kicks in 'org' or 'python'
    ;;   src blocks.
    ;; TODO Should be reported upstream!
    (puthash "org" #'ignore org-eldoc-local-functions-cache)
    (puthash "plantuml" #'ignore org-eldoc-local-functions-cache)
    (puthash "python" #'python-eldoc-function org-eldoc-local-functions-cache)))

;;;; Add padding to headings

;; The functions are in helheim-org-lib.el, which is loaded after Org.
(defcustom helheim-org-heading-padding 1.6
  "Add extra padding to Org mode headings to make them more spacious.
This is done by increasing the height of the space character between the stars
that denotes the heading level and the heading text. See help for
`set-face-attribute' -> `:height' for the meaning of the value.

If nil — extra padding will be disabled.

Must be set with `setopt' function!"
  :type '(choice (const :tag "No extra padding" nil)
                 (number :tag "Height of the space after the stars"))
  :group 'helheim-org
  :set (lambda (symbol value)
         (set-default symbol value)
         (if value
             (let ((face (make-face 'helheim-org-heading-padding-face)))
               (set-face-attribute face nil :height value)
               (add-hook 'org-font-lock-set-keywords-hook
                         'helheim-org--add-padding-to-headings))
           ;; else
           (remove-hook 'org-font-lock-set-keywords-hook
                        'helheim-org--add-padding-to-headings))))

;;;; Prettify symbols mode

(setup org
  ;; You may delete the hooks you don't like with:
  ;;   (remove-hook 'org-mode-hook 'helheim-org-prettify-todo-keywords)
  (:hook org-mode-hook (prettify-symbols-mode
                        helheim-org-prettify-todo-keywords
                        helheim-org-prettify-blocks
                        helheim-org-local-variables-h))
  (:setopt org-todo-keywords
           '((sequence "MAYBE" "TODO" "NEXT" "WAIT" "|" "DONE" "CANCELLED")
             (sequence "READ" "NEXT" "|" "DONE"))))

(defun helheim-org-local-variables-h ()
  (setq prettify-symbols-compose-predicate #'helheim-org-prettify-compose-p))

(defcustom helheim-org-todo-keyword-symbols
  '(("MAYBE"     . ?󰒅) ; 󰔌
    ("TODO"      . ?󰄱) ; 󰝣
    ("NEXT"      . ?󰡖) ; 󱗝
    ("WAIT"      . ?)
    ("DONE"      . ?󰄵) ; 󰱒 
    ("CANCELLED" . ?󰅘)
    ("READ"      . ?󰃃))
  "Glyphs that `prettify-symbols-mode' shows in place of TODO keywords.
An alist of (KEYWORD . CHARACTER). The default glyphs need a Nerd Font;
keywords that are not in the list are shown as text. Set it to nil to
show every keyword as text.

Keep it in step with `org-todo-keywords'. A change shows in Org buffers
opened afterwards."
  :type '(alist :key-type (string :tag "Keyword")
                :value-type (character :tag "Glyph"))
  :group 'helheim-org)

(defcustom helheim-org-block-symbols
  '(("#+begin_src"     . ?)
    ("#+end_src"       . ?)
    ("#+begin_example" . ?)
    ("#+end_example"   . ?)
    ("#+begin_quote"   . ?)
    ("#+end_quote"     . ?))
  "Glyphs that `prettify-symbols-mode' shows in place of block keywords.
An alist of (KEYWORD . CHARACTER). Write KEYWORD in lower case: the
upper-case spelling gets the same glyph. The default glyphs need a Nerd
Font. Set it to nil to show the keywords as text.

A change shows in Org buffers opened afterwards."
  :type '(alist :key-type (string :tag "Keyword")
                :value-type (character :tag "Glyph"))
  :group 'helheim-org)

(defun helheim-org-prettify-todo-keywords ()
  "Beautify org mode \"todo\" keywords using `prettify-symbols-mode'.
The glyphs come from `helheim-org-todo-keyword-symbols'."
  (cl-callf append prettify-symbols-alist
    (copy-sequence helheim-org-todo-keyword-symbols)))

(defun helheim-org-prettify-blocks ()
  "Beautify org mode block keywords using `prettify-symbols-mode'.
The glyphs come from `helheim-org-block-symbols'."
  (cl-callf append prettify-symbols-alist
    (mapcan (lambda (x) (list x (cons (upcase (car x)) (cdr x))))
            helheim-org-block-symbols)))

;;;; ID format

;; Use ISO 8601 timestamp.
(setup org-id
  (:setopt org-id-method 'ts
           org-id-ts-format helheim-id-format
           org-id-link-to-org-use-id 'create-if-interactive))

;;;; org-attach

;; FIX: Link to attachment can't be oppend before `org-attach' is loaded,
;;   and `org-open-at-point' loads it only for headings, but not for links.
(with-eval-after-load 'org
  (add-to-list 'org-modules 'org-attach)
  (require 'org-attach))

(setup org-attach
  (:after org)
  (:setopt org-attach-id-dir (expand-file-name "org-attach/" org-directory)
           org-attach-method 'mv ;; move
           org-attach-store-link-p 'attached
           org-attach-preferred-new-method 'id
           org-attach-dir-relative t
           org-attach-sync-delete-empty-dir t
           org-attach-id-to-path-function-list '(helheim-org-attach-id-ts-folder-format
                                                 org-attach-id-uuid-folder-format
                                                 identity)
           org-attach-auto-tag "ATTACH")
  (add-to-list 'org-tags-exclude-from-inheritance org-attach-auto-tag)
  ;;
  (with-eval-after-load 'org-keys
    (:keymap org-mode-map
      (:bind [remap org-attach] 'helheim-org-attach)))
  ;;
  (:setopt org-attach-commands
           '(((?a ?\C-a) org-attach-attach
              "Select a file and attach it to the task, using `org-attach-method'.")
             ((?c ?\C-c) org-attach-attach-cp
              "Attach a file using copy method.")
             ((?m ?\C-m) org-attach-attach-mv
              "Attach a file using move method.")
             ((?l ?\C-l) org-attach-attach-ln
              "Attach a file using link method.")
             ((?y ?\C-y) org-attach-attach-lns
              "Attach a file using symbolic-link method.")
             ((?u ?\C-u) org-attach-url
              "Attach a file from URL (downloading it).")
             ((?b) org-attach-buffer
              "Select a buffer and attach its contents to the task.")
             ((?n ?\C-n) org-attach-new
              "Create a new attachment, as an Emacs buffer.")
             ((?z ?\C-z) org-attach-sync
              "Synchronize the current node with its attachment\n directory, in case \
you added attachments yourself.\n")
             ((?o ?\C-o) org-attach-open
              "Open current node's attachments.")
             ((?O) org-attach-open-in-emacs
              "Like \"o\", but force opening in Emacs.")
             ((?f ?\C-f) org-attach-reveal-in-emacs
              "Open current node's attachment directory in Dired.  Create if missing.")
             ((?F) org-attach-reveal
              "Like \"f\", but try to open in system file manager.\n")
             ((?d ?\C-d) org-attach-delete-one
              "Delete one attachment, you will be prompted for a file name.")
             ((?D) org-attach-delete-all
              "Delete all of a node's attachments.  A safer way is\n to open the \
directory in dired and delete from there.\n")
             ((?s ?\C-s) org-attach-set-directory
              "Set a specific attachment directory for this entry. Sets DIR property.")
             ((?S ?\C-S) org-attach-unset-directory
              "Unset the attachment directory for this entry.  Removes DIR property.")
             ((?q) (lambda () (interactive) (message "Abort")) "Abort."))))

;;;; images

(defcustom helheim-org-image-width-fraction 0.85
  "Default width of inline images, as a fraction of `fill-column'.
An image link with no width attribute (#+ATTR_ORG: :width ...) is shown
this wide: 0.85 means 85% of the width of `fill-column' characters. The
width is worked out in the buffer each time images are displayed, for a
graphical frame only, and stored in `org-image-actual-width' locally.

Set it to nil to leave `org-image-actual-width' alone, for example to
show images at their real size, limited by `org-image-max-width'."
  :type '(choice (const :tag "Leave `org-image-actual-width' alone" nil)
                 (number :tag "Fraction of `fill-column'"))
  :group 'helheim-org)

(defun helheim-org-image-width ()
  "Return the image width in pixels for the current buffer, or nil.
See `helheim-org-image-width-fraction'."
  (when (and helheim-org-image-width-fraction
             (display-graphic-p))
    (round (* helheim-org-image-width-fraction
              fill-column
              (default-font-width)))))

(defun helheim-org--set-image-width (&rest _)
  "Set `org-image-actual-width' in the current Org buffer.
Runs before Org displays images, so the font and `fill-column' of the
buffer are known. At startup neither is: a daemon has no graphical frame
yet and reports a font one pixel wide."
  (when-let* (((derived-mode-p 'org-mode))
              (width (helheim-org-image-width)))
    (setq-local org-image-actual-width (list width))))

(setup org
  (:setopt org-startup-with-inline-images t
           org-cycle-inline-images-display t)
  (advice-add 'org-link-preview-region :before #'helheim-org--set-image-width))

;;;; org-cliplink

(setup org-cliplink
  (:install t)
  (:command org-cliplink-retrieve-title-synchronously
            org-cliplink-org-mode-link-transformer)
  (:setopt org-cliplink-max-length nil
           org-cliplink-ellipsis "…")
  (with-eval-after-load 'org-keys
    (:keymap org-mode-map
      (:bind [remap org-insert-link] 'helheim-org-insert-link))))

;;;; agenda

(setup org-agenda
  ;; Depth 90 to run after anything that changes tags appearence.
  (add-hook 'org-agenda-finalize-hook #'helheim-org-agenda-align-tags-h 90)
  (:hook org-agenda-mode-hook
         (defun helheim-org-agenda-mode-h ()
           ;; Use "C-w r" to revert org agenda buffer.
           (setq-local revert-buffer-function (lambda (&rest _)
                                                (org-agenda-redo))))))

;;; .
(provide 'helheim-org)
;;; helheim-org.el ends here
