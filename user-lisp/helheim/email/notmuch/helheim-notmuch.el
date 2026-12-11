;;; helheim-notmuch.el            -*- lexical-binding: t; no-byte-compile: t -*-
;;; Customizing

(defgroup helheim-notmuch nil
  "Helheim's Notmuch configuration."
  :group 'helheim
  :prefix "helheim-notmuch-")

(defcustom +notmuch-delete-tags '("+trash")
  "Tags applied to mark email for deletion.
The delete commands read it each time. The \"d\" and \"t\" entries of
the tag menu (`notmuch-tagging-keys') are built from it when Notmuch
is loaded, so set it before that."
  :type '(repeat string)
  :group 'helheim-notmuch)

(defcustom +notmuch-spam-tags '("+spam")
  "Tags applied to mark email as spam.
The \"s\" entry of the tag menu (`notmuch-tagging-keys') is built from
it when Notmuch is loaded, so set it before that."
  :type '(repeat string)
  :group 'helheim-notmuch)

(defcustom helheim-notmuch-attachment-directory "~/Downloads/"
  "Directory offered first when you save an attachment of a message.
It becomes the `default-directory' of the buffers that show a message.
When the directory does not exist, or the value is nil, those buffers
keep the directory they would have anyway."
  :type '(choice (const :tag "Leave `default-directory' alone" nil)
                 directory)
  :group 'helheim-notmuch)

;;; Config

(setup mm-decode
  (:setopt mm-html-inhibit-images nil
           mm-inline-text-html-with-w3m-keymap t
           mm-html-inhibit-images nil
           gnus-inhibit-images nil)
  (:after-load
    (when (executable-find "w3m")
      (:setopt mm-text-html-renderer 'gnus-w3m)
      ;; (:setopt mm-text-html-renderer 'w3m) ;; requires external `w3m' package
      ;; (:setopt mm-text-html-renderer 'w3m-standalone)
      )
    ;; Clean up file names, removing spaces, so that the operating system
    ;; does not get confused.
    (add-to-list 'mm-file-name-rewrite-functions #'mm-file-name-replace-whitespace)))

(setup notmuch
  (:install t)
  ;; Send email settings
  (:setopt mail-user-agent 'notmuch-user-agent
           message-kill-buffer-on-exit t
           message-send-mail-function 'message-send-mail-with-sendmail
           send-mail-function 'sendmail-send-it
           message-sendmail-f-is-evil nil
           ;; Use the 'From' header to tell msmtp which account to use
           mail-specify-envelope-from t
           mail-envelope-from 'header
           message-sendmail-envelope-from 'header
           notmuch-fcc-dirs nil)
  ;; Without msmtp keep the sendmail program Emacs found by itself.
  (when-let* ((msmtp (executable-find "msmtp")))
    (:setopt sendmail-program msmtp))
  (:setopt notmuch-show-logo nil
           ;; notmuch-hello-sections
           ;; notmuch-hello-thousands-separator
           ;; notmuch-column-control 80
           notmuch-search-result-format '(("date" . "%12s ")
                                          ("count" . "%-7s ")
                                          ("authors" . "%-30s ")
                                          ("subject" . "%-72s ")
                                          ("tags" . "(%s)"))
           notmuch-tree-thread-symbols '((prefix . "╾")
                                         (top . "─")
                                         (top-tee . "┬")
                                         (vertical . "│")
                                         (vertical-tee . "├")
                                         (bottom . "╰")
                                         (arrow . "╴"))
           notmuch-hl-line nil ;; Disable Notmuchs' own `hl-line-mode' implementation.
           notmuch-wash-wrap-lines-length 86 ;; message text width
           notmuch-show-indent-messages-width 4)
  (:setopt notmuch-saved-searches
           '(( :name "inbox"    :query "tag:inbox"   :key "i")
             ( :name "unread"   :query "tag:inbox and tag:unread" :key "u")
             ( :name "flagged"  :query "tag:flagged" :key "f")
             ( :name "sent"     :query "tag:sent"    :key "s")
             ( :name "trash"    :query "tag:trash"   :key "t")
             ( :name "spam"     :query "tag:spam"    :key "S")
             ( :name "drafts"   :query "tag:draft"   :key "d")
             ( :name "archive"  :query "not tag:inbox and not tag:trash" :key "a")
             ( :name "all mail" :query "*"           :key "A")))
  (setq-default notmuch-search-oldest-first nil)
  (:hook (notmuch-hello-mode-hook
          notmuch-search-mode-hook
          notmuch-tree-mode-hook
          notmuch-show-mode-hook) helheim-notmuch-setup-revert-function-h)
  (:hook notmuch-show-mode-hook (helheim-notmuch-show-setup-default-directory-h
                                 helheim-notmuch-show-setup-fill-column-h))
  (:after-load
    (advice-add 'notmuch-tree-quit :after #'helheim-notmuch-kill-buffer-a)
    (advice-add 'notmuch-bury-or-kill-this-buffer :after #'helheim-notmuch-kill-buffer-a)
    (load "helheim-notmuch-lib" nil t)
    (load "helheim-notmuch-keys" nil t)))

(defun helheim-notmuch-setup-revert-function-h ()
  (setq-local revert-buffer-function (lambda (&rest _)
                                       (notmuch-refresh-this-buffer))))

(defun helheim-notmuch-show-setup-default-directory-h ()
  "Set the `default-directory' for notmuch show buffer.
It is used as the default directory when you save email attachments.
See `helheim-notmuch-attachment-directory'."
  (when (and helheim-notmuch-attachment-directory
             (file-directory-p helheim-notmuch-attachment-directory))
    (setq default-directory
          (file-name-as-directory
           (expand-file-name helheim-notmuch-attachment-directory)))))

(defun helheim-notmuch-show-setup-fill-column-h ()
  "Make `fill-column' match the width Notmuch wraps message text to."
  (setq-local fill-column notmuch-wash-wrap-lines-length))

(defun helheim-notmuch-kill-buffer-a (&rest _)
  "Update previous buffer when quit from current to reflect changes."
  (when (notmuch-interesting-buffer (current-buffer))
    ;; (notmuch-refresh-this-buffer)
    (notmuch-refresh-all-buffers)))

;;; .
(provide 'helheim-notmuch)
;;; helheim-notmuch.el ends here
