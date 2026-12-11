;;; init.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; A starting point: copy it to init.el and trim.  Each `require' below
;; loads one Helheim module; the comment after it names the options you
;; are most likely to change (M-x customize-group RET helheim lists all).
;; Set an option with `setopt' before the `require' of its module.
;; docs/customizing.org is the guide.
;;
;;; Fonts
;;
;; Set up fonts before anything else so error messages during startup
;; are readable.
;;
;; Press "ga" to see information about the character at the position, font used,
;; faces, overlays, etc. (Press "<F1> k ga" to find out which command is bound
;; to "ga".)

;; Fonts exist only on a graphical display. An Emacs started in a terminal
;; or as a daemon has none while this file loads, so the setup is a function:
;; it runs now if it can, otherwise for the first graphical frame.

(require 'cl-macs)

(cl-defun helheim-set-fontset-font (font charsets &key (fontset t) add)
  "Force some code point diapasons to use particular FONT."
  (declare (indent 1))
  (dolist (charset charsets)
    (set-fontset-font fontset charset font nil add)))

(defun my-setup-fonts (&optional frame)
  "Set up fonts for the first graphical FRAME (default: the selected one)."
  (let ((frame (or frame (selected-frame))))
    (when (and (display-graphic-p frame)
               (fboundp 'set-fontset-font)) ; absent in a build without GUI
      (with-selected-frame frame
        (let* ((font "Cascadia Code") ;; <- replace with your font
               (spec (font-spec :family font :size 13.0 :weight 'normal)))
          (if (not (find-font spec))
              (message "Font `%s' is not installed: keeping the default" font)
            ;; No FRAME argument: this frame and all future ones.
            (set-face-font 'default spec)
            (set-face-font 'fixed-pitch spec)
            ;; Prepend our font to the default fontset to make it the first
            ;; fallback candidate for itself. This matters when text is bold
            ;; or italic and the default font lacks glyphs for those styles
            ;; but does provide them for the regular style. With this change,
            ;; Emacs will use the regular glyphs from the default font when
            ;; bold or italic variants are unavailable, instead of falling
            ;; back to a different font.
            ;;   BUG: Using `font-spec' with `set-fontset-font' doesn't work,
            ;; despite documentation claims it is.
            (set-fontset-font t 'unicode font nil 'prepend)))

      (helheim-set-fontset-font "Symbols Nerd Font Mono"
        '((#xe5fa . #xe6b7) ;; Seti-UI + Custom  
          (#xe700 . #xe8ef) ;; Devicons  
          (#xed00 . #xf2ff) ;; Font Awesome  
          (#xe200 . #xe2a9) ;; Font Awesome Extension  
          (#xe300 . #xe3e3) ;; Weather  
          (#xf400 . #xf533) #x2665 #x26A1 ;; Octicons   ♥ ⚡
          (#x23fb . #x23fe) #x2b58 ;; IEC Power Symbols ⏻ ⏾ ⭘
          (#xf300 . #xf381) ;; Font Logos   
          (#xe000 . #xe00a) ;; Pomicons  
          (#xea60 . #xec1e) ;; Codicons  
          (#x276c . #x2771) ;; Heavy Angle Brackets ❬ ❱
          (#xee00 . #xee0b) ;; Progress  
          (#xf0001 . #xf1af0))) ;; Material Design Icons 󰀁 󱫰

      ;; In the modeline, we’re not restricted by a rigid grid, and non-monospace
      ;; Powerline symbols look better.
      (helheim-set-fontset-font "Symbols Nerd Font"
        `(;; Powerline Symbols
          (#xe0a0 . #xe0a2) ;;  
          (#xe0b0 . #xe0b3) ;;  
          ;; Powerline Extra Symbols
          (#xe0b4 . #xe0c8) ;;  
          (#xe0cc . #xe0d7) ;;  
          #xe0a3 #xe0ca)))   ;;  
      (remove-hook 'after-make-frame-functions #'my-setup-fonts))))

(add-hook 'after-make-frame-functions #'my-setup-fonts)
(my-setup-fonts)

;;; Helheim core

;; In case you use VPN. Also Emacs populates `url-proxy-services' variable
;; from: `https_proxy', `socks_proxy', `no_proxy' environment variables.
;; (setopt url-proxy-services '(("socks" . "127.0.0.1:10808")
;;                              ("https" . "127.0.0.1:10809"))
;;         gnutls-algorithm-priority "NORMAL:-VERS-TLS1.3")

;; Leave out one package of a module, or get a package from elsewhere.
;; Both must be set before `helheim-core' is loaded.
;; (setopt helheim-disabled-packages '(which-key-posframe))
;; (setopt helheim-package-recipes
;;         '((hel-collection :host github :repo "me/hel-collection")))

;; Keep the stock keys of some modes (see `hel-collection-modes').
;; (setopt helheim-hel-collection-excluded-modes '(magit))

;; Options of Hel itself.  Some are read only once, while Hel loads, so set
;; them here, before `helheim-core' loads Hel.
;; (setopt hel-want-zz-scroll-to-center t)

(setopt helheim-package-manager 'elpaca) ;; or 'straight
(require 'helheim-core)

;;; Color theme

;; Save the theme's colors so that the next start opens its first frame in
;; them instead of flashing white.  early-init.el reads the file; see
;; `helheim-startup-colors-file'.  Remove the line to switch this off.
(add-hook 'enable-theme-functions #'helheim-save-startup-colors)

(setup helheim-modus-themes
  (:require t)
  (load-theme 'modus-operandi t))

;; I can recommend `leuven' theme for org-mode work. It has so many nice little
;; touches to spruce up org-mode elements that some users switch to it from
;; their usual dark doom or modus themes when working on org-mode projects.
;;   You may try it with ": load-theme" then type "leuven".
(setup leuven-theme (:install t))

;;; Essentials

(require 'helheim-minibuffer) ; Vertico + Marginalia
(require 'helheim-completion) ; Corfu + Orderless + Cape
(require 'helheim-search)     ; Consult + Deadgrep
(require 'helheim-keybindings)

(require 'helheim-ibuffer)    ; Buffers menu
                              ;   `helheim-ibuffer-group-by-project',
                              ;   `helheim-ibuffer-extra-filter-groups'
(require 'helheim-dired)      ; File-manager
                              ;   `helheim-dired-listing-switches'
(require 'helheim-embark)     ; Context-aware action menus
                              ;   `helheim-embark-act-keys'
;; (setopt helheim-modeline-font nil) ; if you style the mode-line face yourself
(require 'helheim-modeline)   ; Normal people call this "status line"
;; (setopt helheim-outline-modes '(emacs-lisp-mode python-base-mode))
(require 'helheim-outline)    ; See "Outline Mode" in Emacs manual
(require 'helheim-tab-bar)    ; Each tab represents a set of windows, as in Vim

;;; Search

(require 'helheim-consult)  ; A set of search commands with preview
(require 'helheim-deadgrep) ; Interface for Ripgrep in Emacs

;;; IDE

(require 'helheim-xref)     ; Go to definition framework
(require 'helheim-snippets) ; Snippets engine

(require 'helheim-eglot)    ; eglot + flymake (both built-in)
                            ;   `helheim-eglot-missing-server',
                            ;   `helheim-eglot-disabled-modes'
;; or
;; (require 'helheim-flycheck) ; Diagnostics
;; (require 'helheim-lsp-mode) ; Lsp-mode

;;; Version control

(require 'helheim-magit)
(require 'helheim-diff-hl)  ; git gutter indicators

;;; Org mode

;; Set `org-directory' before the Org modules: they derive the daily
;; notes, attachment and agenda locations from it.
(setopt org-directory (expand-file-name "~/notes/")
        ;; Optional. Which Org modules to load.
        ;; Place cursor on variable and press "M" to see all possible values.
        org-modules '(ol-bibtex ol-docview ol-info))
;; A first start has no notes yet; Org Node indexes the folder at once.
(make-directory org-directory t)

(require 'helheim-org)         ; `helheim-org-image-width-fraction',
                               ; `helheim-org-todo-keyword-symbols'
(require 'helheim-org-node)    ; `helheim-org-node-extra-agenda-files'
(require 'helheim-daily-notes) ; `helheim-daily-notes-directory'

; (require 'helheim-latex) ; Fast LaTeX math entry and previews
;                          ; `helheim-latex-preview-at-startup'

;;; Major modes

(require 'helheim-cpp)
(require 'helheim-emacs-lisp)
(require 'helheim-json)
(require 'helheim-markdown)
(require 'helheim-lua)
(require 'helheim-sh)

;;; Terminal emulators

; (require 'helheim-ghostel) ; based on libghostty (Zig) -- same as in Ghostty
; (require 'helheim-vterm)   ; based on libvterm (C) -- same as in Neovim

;;; LLM

; (require 'helheim-agent-shell)
; (require 'helheim-mcp-server) ; `helheim-mcp-server-autostart'

;;; Extra facilities

; (require 'helheim-browser) ; Synchronize online text editor with Emacs buffer
; (require 'helheim-notmuch) ; Notmuch email client
; (require 'helheim-whisper) ; Speech to text conversion
; (require 'helheim-edit-indirect) ; Alternative "zn" binding

;;; Your own settings
;;
;; Use `setopt', which module defaults never override.  (Options of Hel are
;; best set before `helheim-core': see above.)  Leader keys go
;; under C-c: "C-c o s" is SPC o s.  After SPC the letters c, x, m and g
;; are taken by hel-leader; h, k, q and z are free.

;; (setopt hel-want-fine-undo nil) ; undo a whole Insert-state session at once
;; (keymap-global-set "C-c o s" '("scratch" . scratch-buffer))

;;; init.el ends here
