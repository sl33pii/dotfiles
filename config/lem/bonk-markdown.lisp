;;;; bonk-markdown.lisp — vista previa de Markdown dentro de Lem
;;;;
;;;; C-c C-c p en un .md enseña el documento renderizado en una ventana de Lem,
;;;; al lado del fuente, y lo mantiene al día mientras escribes.  C-c C-c l lo
;;;; abre en el navegador (lo que hacía antes C-c C-c p).
;;;;
;;;; Cómo, depende del frontend:
;;;;
;;;;   - `lem' (SDL2) no dibuja HTML, pero sí imágenes.  Un proceso aparte,
;;;;     bonk-md-render.py, tiene una página WebKit que nadie ve y va dando
;;;;     trozos de ella en PNG; aquí se pintan en la ventana de la vista previa
;;;;     (tipo de vista :bonk-image).  Necesita python3 con PyGObject,
;;;;     WebKitGTK 6.0 y weston.
;;;;   - `lem-webview' dibuja HTML: la vista previa es un buffer HTML (:bonk-html).
;;;;   - `lem-ncurses', o si falta algo de lo de arriba: el navegador.
;;;;
;;;; El Markdown lo pasa a HTML md2html, no el renderizador de Lem (ver más
;;;; abajo por qué); eso vale también para la vista del navegador.
;;;;
;;;; Lo carga init.lisp (sección 7).  No toca el repo de Lem; usa de él tres
;;;; cosas internas: lem-markdown-mode/internal::*view-type*,
;;;; lem-markdown-mode/preview/preview::render (envuelta con sb-int:encapsulate)
;;;; y lem-core::need-to-redraw.

(in-package :lem-user)

;;; ---------------------------------------------------------------------------
;;; Ajustes
;;; ---------------------------------------------------------------------------
(defvar *bonk-markdown-preview-delay* 300
  "Milisegundos sin teclear antes de refrescar la vista previa de Markdown.")

(defvar *bonk-markdown-preview-font-scale* 0.62
  "Tamaño de la letra de la vista previa (SDL2), como fracción del alto de una
línea de Lem.  Con 0.62 el texto sale más o menos como el del editor.")

(defvar *bonk-markdown-preview-follow* t
  "Si no es NIL, la vista previa (SDL2) sigue al cursor del fuente.")

(defvar *bonk-markdown-renderer*
  (and *load-truename*
       (uiop:native-namestring (merge-pathnames "bonk-md-render.py" *load-truename*)))
  "El programa que renderiza a PNG para la ventana SDL2.")

(defvar *bonk-markdown-cache-directory*
  (merge-pathnames ".cache/lem-preview/markdown/" (user-homedir-pathname))
  "Donde van el HTML y el PNG de paso de la vista previa SDL2.")

;;; ---------------------------------------------------------------------------
;;; Markdown -> HTML (común a todas las vistas, también la del navegador)
;;; ---------------------------------------------------------------------------
;;; El renderizador de Lem (3bmd) no vale para archivos grandes: con una guía
;;; de 258 KB gasta unos 580 MB de memoria por pasada, y Lem tiene 1 GB: a la
;;; segunda pasada (el primer refresco) Lem muere con "Heap exhausted".  Así
;;; que la función de Lem que renderiza se envuelve: usa md2html (md4c, en C:
;;; 2 ms para ese archivo, y con tablas de GitHub) y solo cae en 3bmd si no
;;; hay md2html y el archivo es pequeño.
(defvar *bonk-markdown-3bmd-limit* 60000
  "Caracteres a partir de los cuales no se deja a 3bmd renderizar.")

(defun bonk/markdown-md2html (text)
  "El HTML de TEXT hecho por md2html, o NIL si no está o falla."
  (and (exist-program-p "md2html")
       (ignore-errors
        (with-input-from-string (input text)
          (uiop:run-program '("md2html" "--github")
                            :input input
                            :output :string
                            :external-format :utf-8)))))

(sb-int:unencapsulate 'lem-markdown-mode/preview/preview::render 'bonk-md2html)
(sb-int:encapsulate
 'lem-markdown-mode/preview/preview::render 'bonk-md2html
 (lambda (original text)
   (cond ((bonk/markdown-md2html text))
         ((> (length text) *bonk-markdown-3bmd-limit*)
          (editor-error "Vista previa de Markdown: archivo demasiado grande para el renderizador de Lem; instala md2html (paquete md4c)"))
         (t (funcall original text)))))

(defun bonk/markdown-to-html (text)
  "El cuerpo HTML de TEXT."
  (lem-markdown-mode/preview/preview::render text))

(defun bonk/markdown-style (&key foreground background font-size)
  "El CSS de la vista previa.  BACKGROUND a NIL deja el fondo transparente (en
lem-webview se ve el del editor); FONT-SIZE en píxeles."
  (let ((dark (display-dark-p)))
    (format nil "<style>
html { ~@[background: ~A;~] }
body { color: ~A; font-family: sans-serif; font-size: ~Dpx; line-height: 1.55;
       margin: 0; padding: 0.5em 1.5em 3em; max-width: 52em; overflow-wrap: break-word; }
::-webkit-scrollbar { display: none; }
a { color: ~A; }
h1, h2 { border-bottom: 1px solid ~A; padding-bottom: 0.2em; }
code, pre { font-family: monospace; font-size: 0.92em; background: ~A; border-radius: 4px; }
code { padding: 0.1em 0.3em; }
pre { padding: 0.8em 1em; white-space: pre-wrap; overflow-wrap: anywhere; }
pre code { padding: 0; background: none; font-size: 1em; }
blockquote { margin-left: 0; padding-left: 1em; border-left: 3px solid ~A; opacity: 0.85; }
table { border-collapse: collapse; }
th, td { border: 1px solid ~A; padding: 0.3em 0.7em; }
img { max-width: 100%; height: auto; }
hr { border: 0; border-top: 1px solid ~A; }
li.task-list-item { list-style: none; margin-left: -1.3em; }
</style>"
            background
            (or foreground (if dark "#d8d8d8" "#222222"))
            (or font-size 16)
            (if dark "#7ab7ff" "#0b57d0")
            (if dark "#555555" "#cccccc")
            (if dark "rgba(255,255,255,0.08)" "rgba(0,0,0,0.06)")
            (if dark "#777777" "#aaaaaa")
            (if dark "#555555" "#cccccc")
            (if dark "#555555" "#cccccc"))))

;;; ---------------------------------------------------------------------------
;;; Sin vista previa abierta, editar no renderiza nada
;;; ---------------------------------------------------------------------------
;;; markdown-mode llama a `on-change' del tipo de vista `*view-type*' en cada
;;; tecla, y su valor de fábrica es :external-browser, cuyo `on-change'
;;; renderiza el documento entero aunque nunca se haya abierto el navegador.
;;; Con 3bmd y una guía grande eso es más de un segundo y cientos de MB por
;;; tecla: Lem muere con "Heap exhausted" a la segunda.  Aquí el valor de
;;; reposo es un tipo de vista sin métodos (no hace nada), y la vista del
;;; navegador pasa a ser :bonk-browser, que solo renderiza si hay un navegador
;;; conectado y cuando hay una pausa.
(defun bonk/markdown-idle-view ()
  (setf lem-markdown-mode/internal::*view-type* :bonk-idle))

(bonk/markdown-idle-view)

(defvar *bonk-markdown-browser-timer* nil)

(defun bonk/markdown-browser-connected-p (buffer)
  "Si hay algún navegador enseñando la vista previa de BUFFER."
  (ignore-errors
   (alexandria:when-let
       (server (lem-markdown-mode/preview/external-browser::buffer-server buffer))
     (and (trivial-ws:clients server) t))))

(defmethod lem-markdown-mode/internal:preview (buffer (view-type (eql :bonk-browser)))
  (lem-markdown-mode/internal:preview buffer :external-browser))

(defmethod lem-markdown-mode/internal:on-save (buffer (view-type (eql :bonk-browser)))
  (when (bonk/markdown-browser-connected-p buffer)
    (lem-markdown-mode/internal:on-save buffer :external-browser)))

(defmethod lem-markdown-mode/internal:on-kill (buffer (view-type (eql :bonk-browser)))
  (lem-markdown-mode/internal:on-kill buffer :external-browser))

(defmethod lem-markdown-mode/internal:on-change (buffer (view-type (eql :bonk-browser)))
  (when (bonk/markdown-browser-connected-p buffer)
    (when *bonk-markdown-browser-timer*
      (stop-timer *bonk-markdown-browser-timer*))
    (setf *bonk-markdown-browser-timer*
          (start-timer (make-idle-timer
                        (lambda ()
                          (when (and (not (deleted-buffer-p buffer))
                                     (bonk/markdown-browser-connected-p buffer))
                            (lem-markdown-mode/internal:on-save buffer :external-browser)))
                        :name "bonk-markdown-browser")
                       *bonk-markdown-preview-delay*))))

;;; ---------------------------------------------------------------------------
;;; Resaltado de Markdown en archivos grandes
;;; ---------------------------------------------------------------------------
;;; El resaltador de markdown-mode recorre el buffer ENTERO en cada tecla y en
;;; cada desplazamiento ("always scan the entire buffer", syntax-parser.lisp), y
;;; vuelve a colorear todos los bloques de código con la sintaxis de su
;;; lenguaje.  En una guía de 258 KB son de 0,3 a 0,7 s por tecla.
;;;
;;; Aquí, en buffers grandes, solo se recorre lo que hace falta: las líneas
;;; pedidas, alargadas hasta cubrir enteros los bloques ``` que toquen.  Para
;;; saber qué líneas caen dentro de un bloque sí hay que mirar todas, pero solo
;;; si empiezan por ```, que es barato.  Si el número de bloques cambia (se
;;; abrió, cerró o borró uno), lo de después ya no vale y se recorre todo, como
;;; hace Lem.
(defvar *bonk-markdown-local-scan-lines* 800
  "A partir de cuántas líneas el resaltado de Markdown deja de recorrer el
buffer entero en cada cambio.")

(defun bonk/markdown-fences (buffer first-line last-line)
  "Mira los bloques ``` de BUFFER con la misma regla que el resaltador de Lem
(abre una línea que empieza por ```, cierra una que es solo ```).  Devuelve la
primera y la última línea que hay que recorrer para cubrir FIRST-LINE..LAST-LINE
con sus bloques enteros, y una firma de la estructura (cuántos bloques hay y si
el último queda sin cerrar)."
  (let ((opened nil)
        (blocks 0)
        (number 0))
    (with-point ((point (buffer-start-point buffer)))
      (loop
        (incf number)
        (let* ((line (line-string point))
               (fence (and (>= (length line) 3)
                           (char= #\` (char line 0) (char line 1) (char line 2)))))
          (cond (opened
                 (when (and fence (= (length line) 3))
                   (when (and (<= opened last-line) (>= number first-line))
                     (setf first-line (min first-line opened)
                           last-line (max last-line number)))
                   (setf opened nil)))
                (fence
                 (setf opened number)
                 (incf blocks))))
        (unless (line-offset point 1)
          (return))))
    (when (and opened (<= opened last-line))
      (setf first-line (min first-line opened)
            last-line number))
    (values first-line last-line (cons blocks (and opened t)))))

(defmethod lem/buffer/internal::%syntax-scan-region :around
    ((parser lem-markdown-mode/syntax-parser::syntax-parser) start end)
  (let ((buffer (point-buffer start)))
    (if (< (buffer-nlines buffer) *bonk-markdown-local-scan-lines*)
        (call-next-method)
        (multiple-value-bind (first-line last-line signature)
            (bonk/markdown-fences buffer
                                  (line-number-at-point start)
                                  (line-number-at-point end))
          (cond ((not (equal signature (buffer-value buffer 'bonk-markdown-fences)))
                 (setf (buffer-value buffer 'bonk-markdown-fences) signature)
                 (call-next-method))
                (t
                 (with-point ((from start)
                              (to end))
                   (move-to-line from first-line)
                   (line-start from)
                   (move-to-line to last-line)
                   (unless (line-offset to 1)
                     (buffer-end to))
                   (remove-text-property from to :attribute)
                   (lem-markdown-mode/syntax-parser::scan-region from to))))))))

;;; ---------------------------------------------------------------------------
;;; Tipo de vista :bonk-html (lem-webview): un buffer HTML de Lem
;;; ---------------------------------------------------------------------------
;;; En vez del :html-buffer de Lem (M-x markdown-preview): aquel deja el HTML
;;; sin estilos (texto negro sobre el fondo oscuro del tema), solo se refresca
;;; si alguien cambia *view-type* a mano, y reabre la ventana en cada tecla.
(defvar *bonk-markdown-html-timer* nil)

(defun bonk/markdown-html-name (buffer)
  (format nil "*Markdown Preview ~A*" (buffer-name buffer)))

(defun bonk/markdown-html-body (buffer)
  (concatenate 'string
               (bonk/markdown-style)
               (bonk/markdown-to-html (buffer-text buffer))))

(defun bonk/markdown-html-refresh (buffer)
  "Cambia el contenido de la vista previa de BUFFER, si sigue en alguna ventana."
  (let* ((preview (and (not (deleted-buffer-p buffer))
                       (get-buffer (bonk/markdown-html-name buffer))))
         (window (and preview (first (get-buffer-windows preview)))))
    (when window
      (js-eval window
               (format nil "document.getElementById(\"main\").innerHTML = ~A;"
                       (with-output-to-string (out)
                         (yason:encode (bonk/markdown-html-body buffer) out)))))))

(defmethod lem-markdown-mode/internal:preview (buffer (view-type (eql :bonk-html)))
  (pop-to-buffer
   (make-html-buffer (bonk/markdown-html-name buffer)
                     (format nil "<html><body id=\"main\">~A</body></html>"
                             (bonk/markdown-html-body buffer)))))

(defmethod lem-markdown-mode/internal:on-save (buffer (view-type (eql :bonk-html)))
  (bonk/markdown-html-refresh buffer))

(defmethod lem-markdown-mode/internal:on-change (buffer (view-type (eql :bonk-html)))
  ;; Renderizar en cada tecla es caro en un archivo grande: se espera a una pausa.
  (when (get-buffer (bonk/markdown-html-name buffer))
    (when *bonk-markdown-html-timer*
      (stop-timer *bonk-markdown-html-timer*))
    (setf *bonk-markdown-html-timer*
          (start-timer (make-idle-timer (lambda () (bonk/markdown-html-refresh buffer))
                                        :name "bonk-markdown-html")
                       *bonk-markdown-preview-delay*))))

;;; ---------------------------------------------------------------------------
;;; Tipo de vista :bonk-image (SDL2): la página se pinta como imagen
;;; ---------------------------------------------------------------------------
;;; Una sola vista previa a la vez: un buffer fuente, un buffer `*Markdown
;;; Preview*' y un proceso renderizador.
;;;
;;; El documento puede medir decenas de miles de píxeles de alto, más de lo que
;;; cabe en una textura, así que no se pide entero: se pide una "tesela" de
;;; tres pantallas de alto alrededor de lo que se está mirando.  Desplazarse
;;; dentro de la tesela es solo cambiar qué trozo se dibuja; al salirse de ella
;;; se pide otra.
;;;
;;; Todo esto corre en el hilo del editor.  Las respuestas del renderizador las
;;; lee otro hilo, que las manda al del editor con `send-event'.

(defvar *bonk-md-source* nil "El buffer Markdown que se está previsualizando.")
(defvar *bonk-md-buffer* nil "El buffer de la vista previa.")
(defvar *bonk-md-process* nil "El proceso de bonk-md-render.py.")
(defvar *bonk-md-next-id* 0)
(defvar *bonk-md-loading* nil
  "Plist de la carga en curso (:id :time y lo que será `*bonk-md-doc*'), o NIL.")
(defvar *bonk-md-dirty* nil
  "No es NIL si el fuente cambió mientras había una carga en curso.")
(defvar *bonk-md-doc* nil
  "Plist del documento cargado: :id :height :heads :width :pane-height
:tile-height :source-heads :lines.")
(defvar *bonk-md-shooting* nil "Plist de la captura en curso (:id :doc :time), o NIL.")
(defvar *bonk-md-tile* nil "Plist de la tesela que hay pintada: :doc :y :w :h :image.")
(defvar *bonk-md-scroll* 0 "Píxel del documento que queda arriba en la ventana.")
(defvar *bonk-md-followed-line* nil "La línea del fuente a la que se siguió por última vez.")
(defvar *bonk-md-timer* nil)

(defun bonk/md-image-supported-p ()
  "Si esta ventana puede pintar la vista previa como imagen."
  #+lem-sdl2
  (and *bonk-markdown-renderer*
       (probe-file *bonk-markdown-renderer*)
       (exist-program-p "python3")
       (exist-program-p "weston")
       t)
  #-lem-sdl2 nil)

;;; --- lo que depende de SDL2 ---
(defun bonk/md-cell-size ()
  "Ancho y alto de una celda de texto, en píxeles."
  #+lem-sdl2 (values (lem-sdl2::char-width) (lem-sdl2::char-height))
  #-lem-sdl2 (values 10 20))

(defun bonk/md-colors ()
  "Fondo y texto de la ventana, como cadenas #rrggbb."
  (flet ((hex (color)
           (format nil "#~2,'0X~2,'0X~2,'0X"
                   (color-red color) (color-green color) (color-blue color))))
    (or #+lem-sdl2
        (ignore-errors
         (lem-sdl2/display:with-display (display)
           (list (hex (lem-sdl2/display:display-background-color display))
                 (hex (lem-sdl2/display:display-foreground-color display)))))
        (if (display-dark-p)
            (list "#2d2d2d" "#d8d8d8")
            (list "#ffffff" "#222222")))))

(defun bonk/md-forget-image ()
  "Quita la imagen pintada y libera su memoria."
  #+lem-sdl2
  (ignore-errors
   (when (and *bonk-md-buffer* (not (deleted-buffer-p *bonk-md-buffer*)))
     (lem-sdl2/graphics:clear-drawables *bonk-md-buffer*))
   (alexandria:when-let (image (getf *bonk-md-tile* :image))
     (lem-sdl2/graphics:delete-image image)))
  (setf *bonk-md-tile* nil))

(defun bonk/md-load-image (png)
  (declare (ignorable png))
  #+lem-sdl2 (lem-sdl2/graphics:load-image png)
  #-lem-sdl2 nil)

(defun bonk/md-paint (buffer image offset width height)
  "Dibuja en BUFFER el trozo de IMAGE que empieza en la fila OFFSET."
  (declare (ignorable buffer image offset width height))
  #+lem-sdl2
  (progn
    (lem-sdl2/graphics:clear-drawables buffer)
    (lem-sdl2/graphics:draw-image buffer image
                                  :x 0 :y 0 :width width :height height
                                  :clip-rect (list 0 offset width height))))

;;; --- ventana y medidas ---
(defun bonk/md-live-p (buffer)
  (and buffer (not (deleted-buffer-p buffer))))

(defun bonk/md-window ()
  "La ventana que enseña la vista previa, o NIL."
  (and (bonk/md-live-p *bonk-md-buffer*)
       (first (get-buffer-windows *bonk-md-buffer*))))

(defun bonk/md-pane-size (window)
  "Ancho y alto en píxeles de lo que WINDOW puede pintar."
  (multiple-value-bind (cell-width cell-height) (bonk/md-cell-size)
    (values (max 50 (min 4096 (* cell-width (window-width window))))
            (max 50 (min 4096 (* cell-height (window-height-without-modeline window)))))))

(defun bonk/md-buffer ()
  (if (bonk/md-live-p *bonk-md-buffer*)
      *bonk-md-buffer*
      (let ((buffer (make-buffer "*Markdown Preview*" :temporary t :enable-undo-p nil)))
        (setf (variable-value 'lem/line-numbers:line-numbers :buffer buffer) nil)
        (change-buffer-mode buffer 'bonk-markdown-view-mode)
        (setf (buffer-read-only-p buffer) t)
        (setf *bonk-md-buffer* buffer))))

(defun bonk/md-note (text)
  "Pone TEXT como único contenido del buffer de la vista previa."
  (when (bonk/md-live-p *bonk-md-buffer*)
    (with-buffer-read-only *bonk-md-buffer* nil
      (let ((*inhibit-read-only* t))
        (erase-buffer *bonk-md-buffer*)
        (when text
          (insert-string (buffer-point *bonk-md-buffer*) text))))))

;;; --- el proceso renderizador ---
(defun bonk/md-process-alive-p ()
  (and *bonk-md-process*
       (ignore-errors (uiop:process-alive-p *bonk-md-process*))))

(defun bonk/md-read-loop (process)
  "Lee las respuestas de PROCESS y las pasa al hilo del editor."
  (ignore-errors
   (loop :with stream := (uiop:process-info-output process)
         :for line := (read-line stream nil)
         :while line
         :do (let ((reply (ignore-errors (yason:parse line))))
               (when (hash-table-p reply)
                 (send-event (lambda () (bonk/md-handle-reply process reply)))))))
  (send-event (lambda () (bonk/md-process-ended process))))

(defun bonk/md-ensure-process ()
  (unless (bonk/md-process-alive-p)
    (setf *bonk-md-loading* nil
          *bonk-md-shooting* nil)
    (let ((process (uiop:launch-program (list "python3" *bonk-markdown-renderer*)
                                        :input :stream
                                        :output :stream
                                        :error-output nil
                                        :external-format :utf-8)))
      (setf *bonk-md-process* process)
      (bt2:make-thread (lambda () (bonk/md-read-loop process))
                       :name "bonk-markdown-reader")))
  *bonk-md-process*)

(defun bonk/md-send (&rest fields)
  "Manda al renderizador una orden: FIELDS es clave, valor, clave, valor..."
  (handler-case
      (let ((stream (uiop:process-info-input (bonk/md-ensure-process)))
            (order (make-hash-table :test 'equal)))
        (loop :for (key value) :on fields :by #'cddr
              :do (setf (gethash key order) value))
        (yason:encode order stream)
        (terpri stream)
        (finish-output stream)
        t)
    (error (condition)
      (message "Vista previa de Markdown: no pude hablar con el renderizador: ~A" condition)
      nil)))

(defun bonk/md-kill-process ()
  (alexandria:when-let (process *bonk-md-process*)
    (setf *bonk-md-process* nil)
    (ignore-errors (close (uiop:process-info-input process)))
    (ignore-errors (uiop:terminate-process process))
    ;; Sin esto el proceso muerto se queda como zombi hasta que Lem termine.
    (bt2:make-thread (lambda () (ignore-errors (uiop:wait-process process)))
                     :name "bonk-markdown-reaper")))

(defun bonk/md-process-ended (process)
  (when (eq process *bonk-md-process*)
    (setf *bonk-md-process* nil
          *bonk-md-loading* nil
          *bonk-md-shooting* nil)))

;;; --- de línea del fuente a píxel del documento ---
(defun bonk/md-source-heads (text)
  "Los números de línea de los títulos de TEXT, en orden; y cuántas líneas tiene."
  (let ((heads '())
        (fence nil)
        (previous "")
        (number 0))
    (with-input-from-string (input text)
      (loop :for line := (read-line input nil)
            :while line
            :do (incf number)
                (let* ((trimmed (string-left-trim " " line))
                       (indent (- (length line) (length trimmed)))
                       (fence-here (and (< indent 4)
                                        (>= (length trimmed) 3)
                                        (member (char trimmed 0) '(#\` #\~))
                                        (char= (char trimmed 0) (char trimmed 1) (char trimmed 2))
                                        (char trimmed 0))))
                  (cond (fence
                         (when (eql fence-here fence)
                           (setf fence nil)))
                        (fence-here
                         (setf fence fence-here))
                        ((and (< indent 4)
                              (plusp (length trimmed))
                              (char= (char trimmed 0) #\#)
                              (let ((end (position #\# trimmed :test-not #'char=)))
                                (and (<= (or end (length trimmed)) 6)
                                     (or (null end)
                                         (member (char trimmed end) '(#\space #\tab))))))
                         (push number heads))
                        ;; Título subrayado: una línea de === o --- bajo un párrafo.
                        ((and (< indent 4)
                              (plusp (length trimmed))
                              (member (char trimmed 0) '(#\= #\-))
                              (every (lambda (c) (char= c (char trimmed 0)))
                                     (string-right-trim " " trimmed))
                              (plusp (length (string-trim " " previous)))
                              (not (member (char (string-left-trim " " previous) 0)
                                           '(#\# #\- #\* #\+ #\> #\|))))
                         (push (1- number) heads)))
                  (setf previous (if fence "" line)))))
    (values (nreverse heads) number)))

(defun bonk/md-line-to-y (line)
  "El píxel del documento que corresponde a la línea LINE del fuente.  Entre
título y título se reparte en proporción; si los títulos del fuente y los de
la página no casan, en proporción a todo el documento."
  (let* ((doc *bonk-md-doc*)
         (height (getf doc :height))
         (lines (max 1 (getf doc :lines)))
         (source-heads (getf doc :source-heads))
         (heads (getf doc :heads))
         (anchors (append (list (cons 1 0))
                          (and (= (length source-heads) (length heads))
                               (mapcar #'cons source-heads heads))
                          (list (cons (1+ lines) height)))))
    (loop :for ((line-a . y-a) (line-b . y-b)) :on anchors
          :while line-b
          :when (and (<= line-a line) (< line line-b) (<= y-a y-b))
            :do (return (+ y-a (floor (* (- y-b y-a) (- line line-a))
                                      (- line-b line-a))))
          :finally (return height))))

;;; --- cargar, capturar, pintar ---
(defun bonk/md-file-uri (native)
  "NATIVE (un nombre de archivo o carpeta) como URI file://."
  (with-output-to-string (out)
    (write-string "file://" out)
    (loop :for octet :across (babel:string-to-octets native :encoding :utf-8)
          :for char := (code-char octet)
          :do (if (and (< octet 128)
                       (or (alphanumericp char) (find char "-._~/")))
                  (write-char char out)
                  (format out "%~2,'0X" octet)))))

(defun bonk/md-html-file ()
  (uiop:native-namestring (merge-pathnames "page.html" *bonk-markdown-cache-directory*)))

(defun bonk/md-tile-file ()
  (uiop:native-namestring (merge-pathnames "tile.png" *bonk-markdown-cache-directory*)))

(defun bonk/md-stale-p (request)
  "Si REQUEST (una carga o captura en curso) lleva demasiado sin respuesta."
  (and request (> (- (get-universal-time) (getf request :time)) 8)))

(defun bonk/md-load ()
  "Renderiza el fuente a HTML y pide al renderizador que lo cargue."
  (let ((window (bonk/md-window))
        (source *bonk-md-source*))
    (when (and window (bonk/md-live-p source))
      (when (bonk/md-stale-p *bonk-md-loading*)
        ;; El renderizador no contesta: fuera, y se arranca otro.
        (bonk/md-kill-process)
        (setf *bonk-md-loading* nil
              *bonk-md-shooting* nil))
      ;; Antes de apuntar la carga: arrancar el proceso borra lo que hubiera en curso.
      (ignore-errors (bonk/md-ensure-process))
      (cond (*bonk-md-loading*
             (setf *bonk-md-dirty* t))
            (t
             (setf *bonk-md-dirty* nil)
             (multiple-value-bind (width height) (bonk/md-pane-size window)
               (multiple-value-bind (cell-width cell-height) (bonk/md-cell-size)
                 (declare (ignore cell-width))
                 (let* ((text (buffer-text source))
                        (id (incf *bonk-md-next-id*))
                        (tile-height (min 4096 (* 3 height)))
                        (directory (or (buffer-directory source) (uiop:getcwd))))
                   (destructuring-bind (background foreground) (bonk/md-colors)
                     (ensure-directories-exist *bonk-markdown-cache-directory*)
                     (with-open-file (out (bonk/md-html-file)
                                          :direction :output
                                          :if-exists :supersede
                                          :external-format :utf-8)
                       (format out "<!DOCTYPE html>~%<html><head><meta charset=\"utf-8\">~A</head><body>~A</body></html>~%"
                               (bonk/markdown-style
                                :foreground foreground
                                :background background
                                :font-size (max 8 (round (* cell-height
                                                            *bonk-markdown-preview-font-scale*))))
                               (bonk/markdown-to-html text))))
                   (multiple-value-bind (source-heads lines) (bonk/md-source-heads text)
                     (setf *bonk-md-loading*
                           (list :id id :time (get-universal-time)
                                 :width width :pane-height height
                                 :tile-height tile-height
                                 :source-heads source-heads :lines lines)))
                   (unless (bonk/md-send "cmd" "load" "id" id
                                         "html" (bonk/md-html-file)
                                         "base" (bonk/md-file-uri
                                                 (uiop:native-namestring directory))
                                         "width" width "height" tile-height)
                     (setf *bonk-md-loading* nil))))))))))

(defun bonk/md-max-scroll ()
  (max 0 (- (getf *bonk-md-doc* :height 0)
            (getf *bonk-md-doc* :pane-height 0))))

(defun bonk/md-tile-covers-p ()
  "Si la tesela pintada es del documento actual y contiene lo que hay que ver."
  (let ((tile *bonk-md-tile*)
        (doc *bonk-md-doc*))
    (and tile doc
         (eql (getf tile :doc) (getf doc :id))
         (<= (getf tile :y) *bonk-md-scroll*)
         (<= (+ *bonk-md-scroll* (min (getf doc :pane-height) (getf doc :height)))
             (+ (getf tile :y) (getf tile :h))))))

(defun bonk/md-request-shot ()
  "Pide la tesela de alrededor de `*bonk-md-scroll*'."
  (when (bonk/md-stale-p *bonk-md-shooting*)
    (setf *bonk-md-shooting* nil))
  (let ((doc *bonk-md-doc*))
    (when (and doc (not *bonk-md-shooting*) (not *bonk-md-loading*))
      (let* ((id (incf *bonk-md-next-id*))
             (tile-height (getf doc :tile-height))
             (y (max 0 (min (- (getf doc :height) tile-height)
                            (- *bonk-md-scroll*
                               (floor (- tile-height (getf doc :pane-height)) 2))))))
        (setf *bonk-md-shooting* (list :id id :doc (getf doc :id) :time (get-universal-time)))
        (unless (bonk/md-send "cmd" "shot" "id" id "y" y "out" (bonk/md-tile-file))
          (setf *bonk-md-shooting* nil))))))

(defun bonk/md-draw ()
  "Pinta el trozo de la tesela que toca según `*bonk-md-scroll*'."
  (let ((window (bonk/md-window))
        (tile *bonk-md-tile*))
    (when (and window tile)
      (multiple-value-bind (width height) (bonk/md-pane-size window)
        (let* ((width (min width (getf tile :w)))
               (height (min height (getf tile :h)))
               (offset (max 0 (min (- *bonk-md-scroll* (getf tile :y))
                                   (- (getf tile :h) height)))))
          (handler-case
              (progn
                (bonk/md-paint *bonk-md-buffer* (getf tile :image) offset width height)
                (lem-core::need-to-redraw window)
                (redraw-display))
            (error (condition)
              (message "Vista previa de Markdown: no se pudo dibujar: ~A" condition))))))))

(defun bonk/md-scroll-to (y)
  "Deja el píxel Y del documento arriba en la ventana."
  (when *bonk-md-doc*
    (let ((y (max 0 (min (bonk/md-max-scroll) y))))
      (unless (= y *bonk-md-scroll*)
        (setf *bonk-md-scroll* y)
        ;; Si la tesela no llega, se pinta lo más cercano mientras viene la otra.
        (bonk/md-draw)
        (unless (bonk/md-tile-covers-p)
          (bonk/md-request-shot))))))

(defun bonk/md-follow (&optional force)
  "Lleva la vista previa a la altura del cursor del fuente."
  (when (and *bonk-markdown-preview-follow*
             *bonk-md-doc*
             (bonk/md-live-p *bonk-md-source*))
    (let ((line (line-number-at-point (buffer-point *bonk-md-source*))))
      (when (or force (not (eql line *bonk-md-followed-line*)))
        (setf *bonk-md-followed-line* line)
        ;; La línea del cursor queda a un tercio de la ventana.
        (bonk/md-scroll-to (- (bonk/md-line-to-y line)
                              (floor (getf *bonk-md-doc* :pane-height) 3)))))))

(defun bonk/md-handle-reply (process reply)
  (when (eq process *bonk-md-process*)
    (let ((id (gethash "id" reply))
          (ok (gethash "ok" reply)))
      (cond
        ;; --- respuesta a una carga ---
        ((and *bonk-md-loading* (eql id (getf *bonk-md-loading* :id)))
         (let ((loading *bonk-md-loading*))
           (setf *bonk-md-loading* nil)
           (cond ((not ok)
                  (message "Vista previa de Markdown: ~A" (gethash "error" reply)))
                 (t
                  (setf *bonk-md-doc*
                        (list* :height (gethash "h" reply)
                               :heads (gethash "heads" reply)
                               loading))
                  (setf *bonk-md-scroll* (min *bonk-md-scroll* (bonk/md-max-scroll)))
                  (if *bonk-markdown-preview-follow*
                      (bonk/md-follow t)
                      (bonk/md-draw))
                  ;; La tesela vieja es de otro documento: siempre hace falta otra.
                  (bonk/md-request-shot)))
           (when *bonk-md-dirty*
             (bonk/md-schedule))))
        ;; --- respuesta a una captura ---
        ((and *bonk-md-shooting* (eql id (getf *bonk-md-shooting* :id)))
         (let ((shooting *bonk-md-shooting*))
           (setf *bonk-md-shooting* nil)
           (cond ((not ok)
                  (message "Vista previa de Markdown: ~A" (gethash "error" reply)))
                 ((eql (getf shooting :doc) (getf *bonk-md-doc* :id))
                  (let ((image (ignore-errors (bonk/md-load-image (bonk/md-tile-file)))))
                    (when image
                      (bonk/md-forget-image)
                      (bonk/md-note nil)
                      (setf *bonk-md-tile*
                            (list :doc (getf shooting :doc)
                                  :y (gethash "y" reply)
                                  :w (gethash "w" reply)
                                  :h (gethash "h" reply)
                                  :image image))
                      (bonk/md-draw)))))
           ;; Mientras llegaba, puede que la vista se haya ido a otra parte o que
           ;; el documento sea ya otro: entonces hace falta otra tesela.
           (unless (bonk/md-tile-covers-p)
             (bonk/md-request-shot))))))))

;;; --- refrescar ---
(defun bonk/md-stop-timer ()
  (when *bonk-md-timer*
    (stop-timer *bonk-md-timer*)
    (setf *bonk-md-timer* nil)))

(defun bonk/md-schedule ()
  "Refresca cuando haya una pausa de `*bonk-markdown-preview-delay*' ms."
  (bonk/md-stop-timer)
  (setf *bonk-md-timer*
        (start-timer (make-idle-timer (lambda ()
                                        (setf *bonk-md-timer* nil)
                                        (bonk/md-load))
                                      :name "bonk-markdown-image")
                     *bonk-markdown-preview-delay*)))

(defun bonk/md-stop ()
  "Cierra la vista previa: ventana, buffer y proceso."
  (when (eq lem-markdown-mode/internal::*view-type* :bonk-image)
    (bonk/markdown-idle-view))
  (bonk/md-stop-timer)
  (bonk/md-forget-image)
  (bonk/md-kill-process)
  (let ((buffer *bonk-md-buffer*)
        (source *bonk-md-source*))
    (setf *bonk-md-source* nil
          *bonk-md-buffer* nil
          *bonk-md-doc* nil
          *bonk-md-loading* nil
          *bonk-md-shooting* nil
          *bonk-md-dirty* nil
          *bonk-md-followed-line* nil
          *bonk-md-scroll* 0)
    (when (bonk/md-live-p buffer)
      (dolist (window (get-buffer-windows buffer))
        (when (and (not (deleted-window-p window))
                   (not (one-window-p)))
          (when (eq window (current-window))
            ;; El foco vuelve al fuente si está a la vista; si no, a la de al lado.
            (switch-to-window (or (and (bonk/md-live-p source)
                                       (first (get-buffer-windows source)))
                                  (get-next-window window))))
          (delete-window window)))
      (ignore-errors (delete-buffer buffer)))))

(defun bonk/md-after-command ()
  "Tras cada comando: seguir al cursor, y notar si la vista previa ya no está."
  (when *bonk-md-buffer*
    (ignore-errors
     (let ((window (bonk/md-window)))
       (cond ((or (not (bonk/md-live-p *bonk-md-source*))
                  (not (bonk/md-live-p *bonk-md-buffer*))
                  (null window))
              ;; Cerraron la ventana (C-x 1, q) o mataron un buffer: se acabó.
              (bonk/md-stop))
             (t
              ;; La ventana cambió de tamaño: la página se recoloca a ese ancho.
              (let ((doc (or *bonk-md-loading* *bonk-md-doc*)))
                (when doc
                  (multiple-value-bind (width height) (bonk/md-pane-size window)
                    (unless (and (= width (getf doc :width))
                                 (= height (getf doc :pane-height)))
                      (bonk/md-schedule)))))
              (when (eq (current-buffer) *bonk-md-source*)
                (bonk/md-follow))))))))

(add-hook *post-command-hook* 'bonk/md-after-command)
(add-hook *exit-editor-hook* 'bonk/md-kill-process)

(defmethod lem-markdown-mode/internal:preview (buffer (view-type (eql :bonk-image)))
  (unless (eq buffer *bonk-md-source*)
    ;; Otra fuente: se empieza de cero, con el mismo proceso.
    (bonk/md-stop-timer)
    (bonk/md-forget-image)
    (setf *bonk-md-source* buffer
          *bonk-md-doc* nil
          *bonk-md-followed-line* nil
          *bonk-md-scroll* 0))
  (let ((preview (bonk/md-buffer)))
    (unless *bonk-md-tile*
      (bonk/md-note "Vista previa de Markdown: cargando…"))
    (pop-to-buffer preview)
    (bonk/md-load)))

(defmethod lem-markdown-mode/internal:on-save (buffer (view-type (eql :bonk-image)))
  (when (eq buffer *bonk-md-source*)
    (bonk/md-schedule)))

(defmethod lem-markdown-mode/internal:on-change (buffer (view-type (eql :bonk-image)))
  (when (eq buffer *bonk-md-source*)
    (bonk/md-schedule)))

;;; --- la ventana de la vista previa: teclas para moverse por ella ---
(define-major-mode bonk-markdown-view-mode nil
    (:name "Markdown Preview"
     :keymap *bonk-markdown-view-mode-keymap*))

(defun bonk/md-scroll-by (rows)
  "Mueve la vista previa ROWS filas de texto (negativo: hacia arriba)."
  (multiple-value-bind (cell-width cell-height) (bonk/md-cell-size)
    (declare (ignore cell-width))
    (bonk/md-scroll-to (+ *bonk-md-scroll* (* rows cell-height)))))

(defun bonk/md-page-rows ()
  (let ((window (bonk/md-window)))
    (if window
        (max 1 (floor (window-height-without-modeline window) 2))
        10)))

(define-command bonk-markdown-view-down () ()
  "Baja la vista previa tres filas."
  (bonk/md-scroll-by 3))

(define-command bonk-markdown-view-up () ()
  "Sube la vista previa tres filas."
  (bonk/md-scroll-by -3))

(define-command bonk-markdown-view-page-down () ()
  "Baja la vista previa media pantalla."
  (bonk/md-scroll-by (bonk/md-page-rows)))

(define-command bonk-markdown-view-page-up () ()
  "Sube la vista previa media pantalla."
  (bonk/md-scroll-by (- (bonk/md-page-rows))))

(define-command bonk-markdown-view-top () ()
  "Va al principio de la vista previa."
  (bonk/md-scroll-to 0))

(define-command bonk-markdown-view-bottom () ()
  "Va al final de la vista previa."
  (bonk/md-scroll-to (bonk/md-max-scroll)))

(define-command bonk-markdown-view-quit () ()
  "Cierra la vista previa de Markdown."
  (bonk/md-stop))

(define-key *bonk-markdown-view-mode-keymap* "j" 'bonk-markdown-view-down)
(define-key *bonk-markdown-view-mode-keymap* "k" 'bonk-markdown-view-up)
(define-key *bonk-markdown-view-mode-keymap* "Down" 'bonk-markdown-view-down)
(define-key *bonk-markdown-view-mode-keymap* "Up" 'bonk-markdown-view-up)
(define-key *bonk-markdown-view-mode-keymap* "d" 'bonk-markdown-view-page-down)
(define-key *bonk-markdown-view-mode-keymap* "u" 'bonk-markdown-view-page-up)
(define-key *bonk-markdown-view-mode-keymap* "C-d" 'bonk-markdown-view-page-down)
(define-key *bonk-markdown-view-mode-keymap* "C-u" 'bonk-markdown-view-page-up)
(define-key *bonk-markdown-view-mode-keymap* "Space" 'bonk-markdown-view-page-down)
(define-key *bonk-markdown-view-mode-keymap* "g" 'bonk-markdown-view-top)
(define-key *bonk-markdown-view-mode-keymap* "G" 'bonk-markdown-view-bottom)
(define-key *bonk-markdown-view-mode-keymap* "q" 'bonk-markdown-view-quit)

;; Con vi-mode las teclas de un modo solo mandan sobre las del estado normal si
;; el modo lo declara así (como hacen directory-mode y el dashboard).
(defmethod lem-vi-mode/core:mode-specific-keymaps ((mode bonk-markdown-view-mode))
  (list *bonk-markdown-view-mode-keymap*))

;;; ---------------------------------------------------------------------------
;;; El comando
;;; ---------------------------------------------------------------------------
(defun bonk/markdown-view-type ()
  (cond ((html-support-p (implementation)) :bonk-html)
        ((bonk/md-image-supported-p) :bonk-image)
        (t :bonk-browser)))

(define-command bonk-markdown-preview () ()
  "Vista previa de Markdown dentro de Lem (C-c C-c p).  En la ventana SDL2,
repetirlo sobre el mismo archivo la cierra.  Donde Lem no puede pintarla, se
abre en el navegador."
  (let ((view-type (bonk/markdown-view-type))
        (buffer (current-buffer)))
    (cond ((and (eq view-type :bonk-image)
                (eq buffer *bonk-md-buffer*))
           (bonk/md-stop))
          ((and (eq view-type :bonk-image)
                (eq buffer *bonk-md-source*)
                (bonk/md-window))
           (bonk/md-stop))
          (t
           ;; Los refrescos (al guardar, al cambiar) van al tipo de vista que diga
           ;; esta variable de markdown-mode.
           (setf lem-markdown-mode/internal::*view-type* view-type)
           (lem-markdown-mode/internal:preview buffer view-type)))))

(define-command bonk-markdown-preview-browser () ()
  "Vista previa de Markdown en el navegador (C-c C-c l)."
  ;; Los refrescos van a un solo tipo de vista: la de dentro de Lem se cierra.
  (when *bonk-md-buffer*
    (bonk/md-stop))
  (setf lem-markdown-mode/internal::*view-type* :bonk-browser)
  (lem-markdown-mode/internal:preview (current-buffer) :bonk-browser))

(define-key lem-markdown-mode::*markdown-mode-keymap* "C-c C-c p" 'bonk-markdown-preview)
(define-key lem-markdown-mode::*markdown-mode-keymap* "C-c C-c l" 'bonk-markdown-preview-browser)
