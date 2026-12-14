;;;; bonk-latex.lisp — LaTeX en Lem: modo, LSP (texlab), latexmk y zathura
;;;;
;;;; Lem no trae modo de LaTeX.  Este da resaltado, comentarios (M-/),
;;;; sangría por entornos y llaves, LSP con texlab (completado de comandos,
;;;; \ref y \cite, diagnósticos, ir a la definición...) y estas teclas en un
;;;; .tex, en el mismo C-c C-c que la vista previa de Markdown:
;;;;
;;;;   C-c C-c c   compila con latexmk; si falla, la lista de errores (con
;;;;               saltos, la misma que la de bonk-compile)
;;;;   C-c C-c v   abre el PDF en zathura en la línea del cursor (SyncTeX);
;;;;               si aún no hay PDF, compila antes
;;;;   C-c C-c w   latexmk -pvc: recompila solo cada vez que guardas (otra vez
;;;;               lo para).  zathura recarga solo
;;;;   C-c C-c k   borra los auxiliares (latexmk -c)
;;;;
;;;; Al revés: Ctrl+clic en zathura abre esa línea del .tex aquí.  zathura
;;;; llama a `texlab inverse-search', texlab manda window/showDocument a Lem y
;;;; Lem salta y se trae el foco (niri).
;;;;
;;;; Documento principal: el propio archivo, o el que diga una línea
;;;; "% !TEX root = main.tex" al principio (como texlab, VS Code, TeXShop).
;;;; Motor: el de ~/.config/latexmk/latexmkrc (LuaLaTeX), o el que diga
;;;; "% !TEX program = pdflatex|xelatex|lualatex".
;;;;
;;;; Lo carga init.lisp (sección 7).  Usa de Lem dos cosas internas:
;;;; lem-lsp-mode::initialize (envuelta con sb-int:encapsulate) y
;;;; lem-lsp-mode::*client-capabilities-text*; y de init.lisp
;;;; bonk/add-to-path, bonk/line-indentation, bonk/setup-language y
;;;; bonk/show-compilation.

(in-package :lem-user)

;;; ---------------------------------------------------------------------------
;;; PATH
;;; ---------------------------------------------------------------------------
;; TeX Live está en ~/.local/texlive/<año> (install-tl de usuario).  Lanzado
;; desde rofi Lem no lo tiene en el PATH; se coge el año más nuevo.
(let ((bin (car (last (sort (mapcar #'namestring
                                    (directory (merge-pathnames
                                                ".local/texlive/*/bin/*/"
                                                (user-homedir-pathname))))
                            #'string<)))))
  (when bin
    (bonk/add-to-path bin)))

;;; ---------------------------------------------------------------------------
;;; Resaltado
;;; ---------------------------------------------------------------------------
;; En Lem gana el patrón que empieza antes y, si empiezan igual, el más largo.
;; Por eso \% no es comentario ni \$ abre fórmula sin hacer nada especial: el
;; patrón de "\ + símbolo" empieza un carácter antes.
(defparameter *bonk-latex-sections*
  "\\\\(?:part|chapter|(?:sub){0,2}section|(?:sub)?paragraph)\\*?")

(defparameter *bonk-latex-keywords*
  '("documentclass" "usepackage" "RequirePackage" "input" "include"
    "includeonly" "newcommand" "renewcommand" "providecommand"
    "NewDocumentCommand" "RenewDocumentCommand" "DeclareMathOperator"
    "newenvironment" "renewenvironment" "def" "let" "item" "maketitle"
    "tableofcontents" "appendix" "frontmatter" "mainmatter" "backmatter"
    "bibliography" "bibliographystyle" "addbibresource" "printbibliography"
    "caption" "centering" "frametitle"))

(defparameter *bonk-latex-math-environments*
  "equation|align|alignat|gather|multline|flalign|eqnarray|math|displaymath")

(defun bonk/latex-math-region (begin end)
  "Una fórmula de BEGIN a END.  Dentro, \\$ o \\% no la cierran."
  (make-tm-region begin end
                  :name 'syntax-string-attribute
                  :patterns (make-tm-patterns
                             (make-tm-match "\\\\(?:[a-zA-Z@]+|[^a-zA-Z@\\])])"
                                            :name 'syntax-string-attribute))))

(defvar *bonk-latex-syntax-table*
  (let ((table (make-syntax-table
                :space-chars '(#\space #\tab #\newline)
                :symbol-chars '(#\@)
                :paren-pairs '((#\( . #\)) (#\[ . #\]) (#\{ . #\}))
                :escape-chars '(#\\)
                :line-comment-string "%")))
    (set-syntax-parser
     table
     (make-tmlanguage
      :patterns
      (make-tm-patterns
       ;; Fórmulas: $...$, $$...$$, \(...\), \[...\] y los entornos de
       ;; ecuaciones (\begin{align*} ... \end{align*}).
       (bonk/latex-math-region "\\$\\$" "\\$\\$")
       (bonk/latex-math-region "\\$" "\\$")
       (bonk/latex-math-region "\\\\\\(" "\\\\\\)")
       (bonk/latex-math-region "\\\\\\[" "\\\\\\]")
       (bonk/latex-math-region
        (format nil "\\\\begin\\{(~A)(\\*?)\\}" *bonk-latex-math-environments*)
        "\\\\end\\{\\1\\2\\}")
       ;; \% \$ \\ \{ \& ...
       (make-tm-match "\\\\[^a-zA-Z@]" :name 'syntax-constant-attribute)
       (make-tm-region "%" "$" :name 'syntax-comment-attribute)
       ;; \section{Título}: el comando y el título.
       (make-tm-match (format nil "(~A)(?:\\[[^\\]]*\\])?\\{([^}]*)\\}"
                              *bonk-latex-sections*)
                      :captures (vector nil
                                        (make-tm-name 'syntax-keyword-attribute)
                                        (make-tm-name 'document-header1-attribute)))
       ;; \begin{itemize} \end{itemize}
       (make-tm-match "(\\\\(?:begin|end))\\{([^}]*)\\}"
                      :captures (vector nil
                                        (make-tm-name 'syntax-keyword-attribute)
                                        (make-tm-name 'syntax-type-attribute)))
       ;; \label{clave} \ref{clave} \cite[p. 3]{clave}: la clave.
       (make-tm-match "(\\\\(?:label|(?:eq|page|auto|name|c|C)?ref|[a-zA-Z]*cite[a-zA-Z]*)\\*?)(?:\\[[^\\]]*\\])*\\{([^}]*)\\}"
                      :captures (vector nil
                                        (make-tm-name 'syntax-builtin-attribute)
                                        (make-tm-name 'syntax-variable-attribute)))
       (make-tm-match (format nil "\\\\(?:~{~A~^|~})(?![a-zA-Z@])"
                              *bonk-latex-keywords*)
                      :name 'syntax-keyword-attribute)
       ;; Cualquier otro comando.
       (make-tm-match "\\\\[a-zA-Z@]+\\*?" :name 'syntax-function-name-attribute)
       ;; & de las tablas y ~ (espacio que no parte línea).
       (make-tm-match "[&~]" :name 'syntax-constant-attribute))))
    table))

;;; ---------------------------------------------------------------------------
;;; Sangría
;;; ---------------------------------------------------------------------------
;; La de la línea anterior con texto, un nivel más si esa abre un entorno o
;; deja una llave abierta, y uno menos si esta empieza con \end{...} o "}".
;; \begin{document} no sangra.
(defparameter *bonk-latex-indent* 2)

(defun bonk/latex-code (line)
  "LINE sin el comentario y sin \\{ \\} \\% \\\\."
  (let ((code (ppcre:regex-replace-all "\\\\[{}%\\\\]" line "")))
    (subseq code 0 (or (position #\% code) (length code)))))

(defun bonk/latex-count (regex string)
  (/ (length (ppcre:all-matches regex string)) 2))

(defun bonk/latex-depth-change (line)
  "Cuántos niveles abre LINE (negativo si cierra)."
  (let ((code (bonk/latex-code line)))
    (+ (bonk/latex-count "\\\\begin\\{(?!document\\})" code)
       (- (bonk/latex-count "\\\\end\\{(?!document\\})" code))
       (count #\{ code)
       (- (count #\} code)))))

(defun bonk/latex-calc-indent (point)
  (with-point ((previous point))
    (let ((indent 0)
          (current (string-left-trim '(#\space #\tab) (line-string point))))
      (loop :while (line-offset previous -1)
            :unless (blank-line-p previous)
              :do (let ((line (line-string previous)))
                    (setf indent (bonk/line-indentation line))
                    (when (plusp (bonk/latex-depth-change line))
                      (incf indent *bonk-latex-indent*)))
                  (return))
      (when (ppcre:scan "^(?:\\\\end\\{(?!document\\})|\\})" current)
        (decf indent *bonk-latex-indent*))
      (max 0 indent))))

;;; ---------------------------------------------------------------------------
;;; Modo
;;; ---------------------------------------------------------------------------
(define-major-mode bonk-latex-mode lem/language-mode:language-mode
    (:name "LaTeX"
     :keymap *bonk-latex-mode-keymap*
     :syntax-table *bonk-latex-syntax-table*
     :mode-hook *bonk-latex-mode-hook*)
  (setf (variable-value 'enable-syntax-highlight) t
        (variable-value 'indent-tabs-mode) nil
        (variable-value 'tab-width) 2
        (variable-value 'calc-indent-function) 'bonk/latex-calc-indent
        (variable-value 'lem/language-mode:line-comment) "%"
        (variable-value 'lem/language-mode:insertion-line-comment) "% "))

(define-file-type ("tex" "ltx" "sty" "cls") bonk-latex-mode)

;; .bib: solo resaltado.  Sin LSP a propósito: sería un segundo texlab, y el
;; último que arranca se queda el socket de la búsqueda inversa.  El texlab
;; de los .tex ya lee los .bib para completar \cite.
(defvar *bonk-bibtex-syntax-table*
  (let ((table (make-syntax-table
                :space-chars '(#\space #\tab #\newline)
                :symbol-chars '(#\_ #\- #\: #\.)
                :paren-pairs '((#\( . #\)) (#\{ . #\}))
                :string-quote-chars '(#\")
                :line-comment-string "%")))
    (set-syntax-parser
     table
     (make-tmlanguage
      :patterns
      (make-tm-patterns
       (make-tm-match "^\\s*%.*$" :name 'syntax-comment-attribute)
       (make-tm-match "(@[a-zA-Z]+)\\s*\\{\\s*([^,\\s]*)"
                      :captures (vector nil
                                        (make-tm-name 'syntax-keyword-attribute)
                                        (make-tm-name 'syntax-variable-attribute)))
       (make-tm-match "([a-zA-Z_-]+)\\s*="
                      :captures (vector nil
                                        (make-tm-name 'syntax-function-name-attribute)))
       (lem/language-mode-tools:make-tm-string-region "\"")
       (make-tm-match "\\\\[a-zA-Z@]+|\\\\[^a-zA-Z@]"
                      :name 'syntax-constant-attribute))))
    table))

(define-major-mode bonk-bibtex-mode lem/language-mode:language-mode
    (:name "BibTeX"
     :keymap *bonk-bibtex-mode-keymap*
     :syntax-table *bonk-bibtex-syntax-table*
     :mode-hook *bonk-bibtex-mode-hook*)
  (setf (variable-value 'enable-syntax-highlight) t
        (variable-value 'indent-tabs-mode) nil
        (variable-value 'tab-width) 2
        (variable-value 'lem/language-mode:line-comment) "%"
        (variable-value 'lem/language-mode:insertion-line-comment) "% "))

(define-file-type ("bib") bonk-bibtex-mode)

;;; ---------------------------------------------------------------------------
;;; LSP: texlab
;;; ---------------------------------------------------------------------------
;; Sin ninguno de estos archivos la raíz es el directorio del .tex.
(lem-lsp-mode:define-language-spec (bonk-latex-spec bonk-latex-mode)
  :language-id "latex"
  :root-uri-patterns '(".latexmkrc" "latexmkrc" ".texlabroot" "texlabroot"
                       "Tectonic.toml")
  :command '("texlab")
  :install-command "cargo install --locked --path crates/texlab (en un clon de github.com/latex-lsp/texlab, en un tag)"
  :readme-url "https://github.com/latex-lsp/texlab"
  :connection-mode :stdio)

(bonk/setup-language 'bonk-latex-mode)

;; Búsqueda inversa.  texlab solo manda window/showDocument si el cliente dice
;; que lo entiende, y Lem ni lo dice ni lo atiende.  Al arrancar el texlab se
;; añade eso a las capacidades (solo para él) y se registra quién lo atiende.
(defun bonk/latex-client-capabilities ()
  "Las capacidades de cliente de Lem más window.showDocument."
  (let* ((text lem-lsp-mode::*client-capabilities-text*)
         (brace (1+ (position #\{ text))))
    (concatenate 'string
                 (subseq text 0 brace)
                 "\"window\":{\"showDocument\":{\"support\":true}},"
                 (subseq text brace))))

(defun bonk/latex-json (object &rest keys)
  (dolist (key keys object)
    (setf object (and (hash-table-p object) (gethash key object)))))

(defun bonk/latex-focus-lem ()
  "Si Lem es una ventana de niri, le pasa el foco."
  (when (and (uiop:getenv "NIRI_SOCKET") (exist-program-p "niri"))
    (let* ((json (uiop:run-program '("niri" "msg" "--json" "windows")
                                   :output :string :ignore-error-status t))
           (pid (sb-unix:unix-getpid))
           (window (find pid (ignore-errors (yason:parse json))
                         :key (lambda (window) (bonk/latex-json window "pid")))))
      (when window
        (uiop:run-program (list "niri" "msg" "action" "focus-window" "--id"
                                (princ-to-string (bonk/latex-json window "id")))
                          :ignore-error-status t)))))

(defun bonk/latex-show-document (params)
  "window/showDocument: abre el archivo en la línea que pide texlab."
  (let ((uri (bonk/latex-json params "uri"))
        (line (or (bonk/latex-json params "selection" "start" "line") 0)))
    (send-event
     (lambda ()
       (let ((buffer (find-file-buffer
                      (namestring (lem-lsp-base/utils:uri-to-pathname uri)))))
         (switch-to-buffer buffer)
         (move-to-line (buffer-point buffer) (1+ line))
         (bonk/latex-focus-lem)
         (redraw-display))))
    (lem-lsp-base/type:make-lsp-map "success" t)))

(sb-int:unencapsulate 'lem-lsp-mode::initialize 'bonk-latex)
(sb-int:encapsulate
 'lem-lsp-mode::initialize 'bonk-latex
 (lambda (original workspace continuation)
   (if (typep (lem-lsp-mode::workspace-spec workspace) 'bonk-latex-spec)
       (let ((lem-lsp-mode::*client-capabilities-text*
               (bonk/latex-client-capabilities)))
         (lem-lsp-mode::register-lsp-method workspace "window/showDocument"
                                            'bonk/latex-show-document)
         (funcall original workspace continuation))
       (funcall original workspace continuation))))

;;; ---------------------------------------------------------------------------
;;; latexmk y zathura
;;; ---------------------------------------------------------------------------
(defvar *bonk-latex-viewer* :auto
  "Visor de PDF: :zathura, :okular o :auto (zathura si tiene el plugin de PDF).")

(defvar *bonk-latex-watchers* (make-hash-table :test 'equal)
  "latexmk -pvc en marcha: ruta del documento principal -> proceso.")

(defun bonk/latex-header (file)
  "Las primeras líneas de FILE (ahí van las líneas % !TEX)."
  (with-open-file (in file :external-format :utf-8 :if-does-not-exist nil)
    (when in
      (loop :repeat 30
            :for line := (read-line in nil)
            :while line
            :collect line))))

(defun bonk/latex-magic (file key)
  "El valor de la línea \"% !TEX KEY = valor\" de FILE, si la hay."
  (dolist (line (bonk/latex-header file))
    (ppcre:register-groups-bind (value)
        ((format nil "(?i)^\\s*%\\s*!\\s*TeX\\s+(?:TS-)?~A\\s*=\\s*(.*?)\\s*$" key)
         line)
      (return value))))

(defun bonk/latex-master (&optional (buffer (current-buffer)))
  "El documento principal del buffer, como ruta absoluta."
  (let ((file (buffer-filename buffer)))
    (unless file
      (editor-error "Este buffer no tiene archivo"))
    (let ((root (bonk/latex-magic file "root")))
      (namestring
       (if root
           (merge-pathnames root (uiop:pathname-directory-pathname file))
           file)))))

(defun bonk/latex-pdf (master)
  (namestring (make-pathname :type "pdf" :defaults master)))

(defun bonk/latex-command (master &rest options)
  "latexmk para MASTER, con el motor de su línea % !TEX program si la tiene."
  (let* ((program (bonk/latex-magic master "program"))
         (engine (cond ((null program) nil)
                       ((string-equal program "pdflatex") "-pdf")
                       ((string-equal program "xelatex") "-pdfxe")
                       ((string-equal program "lualatex") "-pdflua"))))
    (append (list "latexmk")
            (and engine (list engine))
            '("-synctex=1" "-interaction=nonstopmode" "-file-line-error")
            options
            (list (file-namestring master)))))

(defun bonk/latex-save-buffers (master)
  "Guarda los buffers modificados del directorio de MASTER (y de debajo)."
  (let ((directory (namestring (uiop:pathname-directory-pathname master))))
    (dolist (buffer (buffer-list))
      (let ((file (buffer-filename buffer)))
        (when (and file
                   (buffer-modified-p buffer)
                   (uiop:string-prefix-p directory (namestring file)))
          (save-buffer buffer))))))

(defun bonk/latex-errors (output)
  "De la salida de latexmk, lo que importa cuando falla: los errores (con su
línea l.N) y el resumen de latexmk."
  (with-output-to-string (out)
    (let ((context 0))
      (dolist (line (uiop:split-string output :separator '(#\newline)))
        (cond ((or (ppcre:scan "^[^\\s:][^:]*:\\d+: " line)
                   (ppcre:scan "^! " line))
               (setf context 0)
               (write-line line out))
              ((ppcre:scan "^l\\.\\d+ " line)
               (setf context 1)
               (write-line line out))
              ((and (plusp context) (ppcre:scan "^\\s" line))
               (decf context)
               (write-line line out))
              ((ppcre:scan "^Latexmk: (?:Missing|Errors|Summary|Undefined)|^Collected error|^  \\S+: |^\\s+Refer to" line)
               (setf context 0)
               (write-line line out)))))))

(defun bonk/latex-run (master &key then)
  "Compila MASTER en otro hilo.  Si sale bien llama a THEN (sin argumentos);
si no, enseña los errores."
  (bonk/latex-save-buffers master)
  (let ((command (bonk/latex-command master))
        (directory (uiop:pathname-directory-pathname master))
        (start (get-internal-real-time)))
    (message "latexmk ~A ..." (file-namestring master))
    (bt2:make-thread
     (lambda ()
       (multiple-value-bind (output error-output status)
           (uiop:run-program command
                             :directory directory
                             :output :string
                             :error-output :output
                             :ignore-error-status t)
         (declare (ignore error-output))
         (send-event
          (lambda ()
            (if (eql status 0)
                (progn
                  (message "PDF listo: ~A (~,1F s)"
                           (file-namestring (bonk/latex-pdf master))
                           (/ (- (get-internal-real-time) start)
                              internal-time-units-per-second))
                  (when then (funcall then)))
                (bonk/show-compilation (format nil "~{~A~^ ~}" command)
                                       directory
                                       (bonk/latex-errors output)
                                       status))
            (redraw-display)))))
     :name "bonk-latex")))

(defun bonk/latex-viewer ()
  (if (eq *bonk-latex-viewer* :auto)
      (if (and (exist-program-p "zathura")
               (directory #p"/usr/lib64/zathura/*.so"))
          :zathura
          :okular)
      *bonk-latex-viewer*))

(defun bonk/latex-open-pdf (master file line)
  "Abre el PDF de MASTER en el sitio de la línea LINE de FILE (SyncTeX).  Si
zathura ya lo tiene abierto, salta ahí en vez de abrir otro."
  (let* ((pdf (bonk/latex-pdf master))
         (command
           (ecase (bonk/latex-viewer)
             (:zathura
              (list "zathura"
                    "-x" "texlab inverse-search -i '%{input}' --line1 %{line}"
                    "--synctex-forward" (format nil "~D:1:~A" line file)
                    pdf))
             (:okular
              (list "okular" "--unique" (format nil "~A#src:~D ~A" pdf line file))))))
    ;; setsid -f: el visor sigue aunque se cierre Lem, y no queda zombi.
    (uiop:run-program (list* "setsid" "-f" command)
                      :output nil :error-output nil :ignore-error-status t)))

(defun bonk/latex-stop-watcher (master)
  "Para el latexmk -pvc de MASTER.  NIL si no había."
  (let ((process (gethash master *bonk-latex-watchers*)))
    (when process
      (remhash master *bonk-latex-watchers*)
      (when (uiop:process-alive-p process)
        ;; latexmk va en su propio grupo de procesos (SBCL lo lanza así); se
        ;; manda al grupo para que caiga también el TeX que esté corriendo.
        (let ((pid (princ-to-string (uiop:process-info-pid process))))
          (uiop:run-program (list "kill" "-TERM" (concatenate 'string "-" pid))
                            :ignore-error-status t)
          (uiop:run-program (list "kill" "-TERM" pid) :ignore-error-status t)))
      (bt2:make-thread (lambda () (uiop:wait-process process))
                       :name "bonk-latex-reap")
      t)))

(defun bonk/latex-stop-all-watchers ()
  (loop :for master :in (alexandria:hash-table-keys *bonk-latex-watchers*)
        :do (bonk/latex-stop-watcher master)))

(add-hook *exit-editor-hook* 'bonk/latex-stop-all-watchers)

(define-command bonk-latex-compile () ()
  "Compila el documento con latexmk (C-c C-c c)."
  (let ((master (bonk/latex-master)))
    (if (gethash master *bonk-latex-watchers*)
        (progn (bonk/latex-save-buffers master)
               (message "Ya lo compila latexmk -pvc al guardar"))
        (bonk/latex-run master))))

(define-command bonk-latex-view () ()
  "Enseña en el PDF la línea del cursor (C-c C-c v)."
  (let ((master (bonk/latex-master))
        (file (buffer-filename (current-buffer)))
        (line (line-number-at-point (current-point))))
    (if (probe-file (bonk/latex-pdf master))
        (bonk/latex-open-pdf master file line)
        (bonk/latex-run master
                        :then (lambda () (bonk/latex-open-pdf master file line))))))

(define-command bonk-latex-watch () ()
  "Arranca o para latexmk -pvc: recompilar cada vez que se guarda (C-c C-c w)."
  (let ((master (bonk/latex-master)))
    (if (bonk/latex-stop-watcher master)
        (message "latexmk -pvc parado")
        (progn
          (bonk/latex-save-buffers master)
          (setf (gethash master *bonk-latex-watchers*)
                (uiop:launch-program (bonk/latex-command master "-pvc" "-view=none")
                                     :directory (uiop:pathname-directory-pathname master)
                                     :output nil
                                     :error-output nil))
          (message "latexmk -pvc: recompila ~A cada vez que guardes (C-c C-c w lo para)"
                   (file-namestring master))))))

(define-command bonk-latex-clean () ()
  "Borra los archivos auxiliares, no el PDF (C-c C-c k)."
  (let ((master (bonk/latex-master)))
    (uiop:run-program (list "latexmk" "-c" (file-namestring master))
                      :directory (uiop:pathname-directory-pathname master)
                      :ignore-error-status t)
    (message "Auxiliares de ~A borrados" (file-namestring master))))

(define-key *bonk-latex-mode-keymap* "C-c C-c c" 'bonk-latex-compile)
(define-key *bonk-latex-mode-keymap* "C-c C-c v" 'bonk-latex-view)
(define-key *bonk-latex-mode-keymap* "C-c C-c w" 'bonk-latex-watch)
(define-key *bonk-latex-mode-keymap* "C-c C-c k" 'bonk-latex-clean)
