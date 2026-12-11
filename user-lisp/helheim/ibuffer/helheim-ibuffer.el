;;; helheim-ibuffer.el            -*- lexical-binding: t; no-byte-compile: t -*-
;;; Customization

(defgroup helheim-ibuffer nil
  "Helheim's Ibuffer configuration."
  :group 'helheim
  :prefix "helheim-ibuffer-")

(defcustom helheim-ibuffer-group-by-project t
  "Non-nil means `ibuffer-jump' shows the buffers grouped by project.
The groups are also saved under the name \"Project\" in
`ibuffer-saved-filter-groups', so with nil here you can still switch to
them by hand with `ibuffer-switch-to-saved-filter-groups'."
  :type 'boolean
  :group 'helheim-ibuffer)

(defcustom helheim-ibuffer-not-project-buffer-filters
  `((mode . (help-mode helpful-mode debugger-mode backtrace-mode))
    (name . ,(eval-when-compile
               (rx string-start
                   (or "*Ibuffer*" "*Messages*" "*Warnings*" "*scratch*")
                   string-end))))
  "Ibuffer filters for buffers that never belong to a project group.
Each element is a filter specification as in `ibuffer-filter-groups',
for example (mode . help-mode) or (name . \"REGEXP\").  A buffer that
matches any of them is left out of the project groups and of the
`project-buffers-viewer' list, even when its directory is in a project."
  :type '(repeat sexp)
  :group 'helheim-ibuffer)

(defcustom helheim-ibuffer-format-project-group-name
  (lambda (directory)
    (format "%s : %s" ;; "%s  %s"
            (file-name-nondirectory (directory-file-name directory))
            directory))
  "Function that returns the title of a project filter group.
It is called with the project root directory, as `project-root' returns
it, and must return a string."
  :type 'function
  :group 'helheim-ibuffer)

(defcustom helheim-ibuffer-extra-filter-groups
  '(("Notmuch" (mode . (notmuch-hello-mode
                        notmuch-search-mode
                        notmuch-tree-mode
                        notmuch-show-mode
                        notmuch-message-mode)))
    ("Files" (or (visiting-file)
                 (mode . dired-mode))))
  "Filter groups listed after the project groups.
Each element is (NAME FILTER...) as in `ibuffer-filter-groups'.  A
buffer goes to the first group it matches, project groups first, so the
order matters.  Buffers that match no group are listed last."
  :type '(repeat (cons :tag "Group"
                       (string :tag "Name")
                       (repeat :tag "Filters" sexp)))
  :group 'helheim-ibuffer)

(defvar helheim-ibuffer-name-column-width)

(defun helheim-ibuffer-formats ()
  "Return Helheim's value for `ibuffer-formats'.
The first format has the columns icon, name and file name relative to
the project; the second one shows full buffer names.  The name column is
`helheim-ibuffer-name-column-width' characters wide."
  (let ((width helheim-ibuffer-name-column-width))
    `(( mark modified read-only locked
        " " (icon 2 2 :left :elide)
        ,(propertize " " 'display `(space :align-to 8))
        (helheim-name ,width ,width :left :elide)
        "  " ;; 2 spaces
        ;; (mode 18 18 :left :elide)
        ;; " "
        project-relative-filename-or-process)
      ( mark modified read-only locked
        " " (icon 2 2 :left :elide)
        ,(propertize " " 'display `(space :align-to 8))
        helheim-name))))

(defcustom helheim-ibuffer-name-column-width 26
  "Width of the buffer name column in Ibuffer, in characters.
Longer names are cut; press \=` in Ibuffer to see them in full.
Setting it with `setopt' or Customize also updates `ibuffer-formats',
unless you gave that option a value of your own."
  :type 'natnum
  :set (lambda (symbol value)
         (let ((old (and (boundp symbol) (helheim-ibuffer-formats))))
           (set-default-toplevel-value symbol value)
           (when (and old
                      (boundp 'ibuffer-formats)
                      (equal ibuffer-formats old))
             (setq ibuffer-formats (helheim-ibuffer-formats)))))
  :group 'helheim-ibuffer)

;;; Config

;; Casual (Transient menu on "?") is installed by helheim-core.  Without it
;; "?" keeps its Ibuffer meaning, see helheim-ibuffer-keys.el.

(setup ibuffer
  (setopt ibuffer-truncate-lines t
          ibuffer-show-empty-filter-groups nil ; Don't show emtpy filter groups
          ;; ibuffer-display-summary nil
          ;; ibuffer-movement-cycle nil
          ibuffer-old-time 2 ;; hours
          ibuffer-directory-abbrev-alist `((,abbreviated-home-dir . "~/"))
          ibuffer-default-sorting-mode 'filename/process
          ;; ibuffer-read-only-char ?%
          ;; ibuffer-modified-char  ?*
          ;; ibuffer-marked-char    ?>
          ;; ibuffer-locked-char    ?L
          ;; ibuffer-deletion-char  ?D
          )
  (:hook ibuffer-mode-hook ibuffer-auto-mode) ; Automatically update Ibuffer.
  ;; Project filter groups
  (progn
    (setq ibuffer-maybe-show-predicates '(helheim-ibuffer-maybe-show-p))
    (advice-add 'ibuffer-generate-filter-groups
                :before #'helheim-ibuffer-update-project-filter-groups)
    ;; <leader> b b
    (define-advice ibuffer-jump (:after (&optional _other-window) helheim)
      (when helheim-ibuffer-group-by-project
        (ibuffer-switch-to-saved-filter-groups "Project")))
    ;; <leader> p C-b
    (setq project-buffers-viewer 'helheim-ibuffer-project-buffers))
  (:after-load
    (load "helheim-ibuffer-lib" nil t)
    (load "helheim-ibuffer-keys" nil t)
    ;;
    (require 'mule-util)
    (setopt ibuffer-eliding-string (truncate-string-ellipsis))
    ;;
    (add-to-list 'ibuffer-help-buffer-modes 'helpful-mode)))

;; Helheim makes "SPC" the prefix of Transient's own commands (see
;; `transient-common-command-prefix' in helheim-core.el).  A menu that also
;; has a suffix on "SPC" then fails to open with "Wrong type argument:
;; command".  Casual's two Ibuffer menus have one, "add a filter rule": it
;; moves to "+".
(defun helheim-ibuffer-move-space-key (menu)
  "Move the suffix of the Transient MENU that is on \`SPC' to \`+'.
Do nothing unless \`SPC' is `transient-common-command-prefix'."
  (when (and (equal (bound-and-true-p transient-common-command-prefix) "SPC")
             (ignore-errors (transient-get-suffix menu "SPC")))
    (transient-suffix-put menu "SPC" :key "+")))

(setup casual-ibuffer
  (:after-load (helheim-ibuffer-move-space-key 'casual-ibuffer-tmenu)))

(setup casual-ibuffer-filter
  (:after-load (helheim-ibuffer-move-space-key 'casual-ibuffer-filter-tmenu)))

;; Ibuffer layout.  `:setopt' keeps a value that the user set with `setopt'.
(setup ibuffer
  (:setopt ibuffer-formats (helheim-ibuffer-formats)))

;;; .
(provide 'helheim-ibuffer)
;;; helheim-ibuffer.el ends here
