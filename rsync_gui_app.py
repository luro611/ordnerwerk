import tkinter as tk
from tkinter import ttk, filedialog, messagebox
import subprocess
import os
import threading
import re

class RsyncGUI:
    def __init__(self, root):
        self.root = root
        self.root.title("rsync GUI - Backup Manager")
        self.root.geometry("900x700")
        self.root.minsize(800, 600)

        # Variablen initialisieren
        self.source_var = tk.StringVar()
        self.destination_var = tk.StringVar()
        self.rsync_path_var = tk.StringVar(value="/usr/bin/rsync")
        self.mode_var = tk.StringVar(value="dry_run")
        self.mode_desc_var = tk.StringVar(value="Führt einen Testlauf aus und zeigt an, was kopiert/gelöscht würde, ohne es tatsächlich zu tun.")
        self.status_var = tk.StringVar(value="Bereit")
        self.progress_var = tk.DoubleVar(value=0.0)

        # GUI-Elemente erstellen
        self.create_widgets()

    def create_widgets(self):
        # Haupt-Container
        main_frame = ttk.Frame(self.root, padding="10")
        main_frame.pack(fill=tk.BOTH, expand=True)

        # ===== Pfadauswahl =====
        path_frame = ttk.LabelFrame(main_frame, text="Pfade", padding=15)
        path_frame.pack(fill=tk.X, pady=5)

        # Quelle
        ttk.Label(path_frame, text="Quelle:").grid(row=0, column=0, sticky=tk.W, pady=2)
        source_entry = ttk.Entry(path_frame, textvariable=self.source_var, width=60)
        source_entry.grid(row=0, column=1, padx=5, pady=2, sticky=tk.EW)
        ttk.Button(path_frame, text="Durchsuchen...", command=self.browse_source).grid(row=0, column=2, padx=5, pady=2)

        # Ziel
        ttk.Label(path_frame, text="Ziel:").grid(row=1, column=0, sticky=tk.W, pady=2)
        dest_entry = ttk.Entry(path_frame, textvariable=self.destination_var, width=60)
        dest_entry.grid(row=1, column=1, padx=5, pady=2, sticky=tk.EW)
        ttk.Button(path_frame, text="Durchsuchen...", command=self.browse_destination).grid(row=1, column=2, padx=5, pady=2)

        # rsync Pfad
        ttk.Label(path_frame, text="rsync Pfad:").grid(row=2, column=0, sticky=tk.W, pady=2)
        rsync_entry = ttk.Entry(path_frame, textvariable=self.rsync_path_var, width=60)
        rsync_entry.grid(row=2, column=1, padx=5, pady=2, sticky=tk.EW)
        ttk.Button(path_frame, text="Testen", command=self.test_rsync).grid(row=2, column=2, padx=5, pady=2)

        # ===== Modusauswahl =====
        mode_frame = ttk.LabelFrame(main_frame, text="Modus", padding=15)
        mode_frame.pack(fill=tk.X, pady=5)

        # Dry Run
        ttk.Radiobutton(
            mode_frame, text="🔄 Dry-Run (Testlauf)",
            variable=self.mode_var, value="dry_run",
            command=self.update_mode_description
        ).pack(anchor=tk.W, pady=2)

        # Echter Lauf
        ttk.Radiobutton(
            mode_frame, text="⚡ Echter Lauf (ohne --delete)",
            variable=self.mode_var, value="real_run",
            command=self.update_mode_description
        ).pack(anchor=tk.W, pady=2)

        # Mit --delete
        ttk.Radiobutton(
            mode_frame, text="🗑️ Mit --delete (exakte Kopie)",
            variable=self.mode_var, value="delete_run",
            command=self.update_mode_description
        ).pack(anchor=tk.W, pady=2)

        # ===== Ausführungsbereich =====
        exec_frame = ttk.Frame(main_frame)
        exec_frame.pack(fill=tk.X, pady=10)

        # Vergrößerter Button mit allen gewünschten Eigenschaften
        execute_btn = tk.Button(  # Verwende direkt tk.Button
            exec_frame,
            text="🚀 rsync ausführen",
            command=self.execute_rsync,
            bg="#0078d7",  # Hintergrundfarbe
            fg="red",   # Textfarbe
            font=('Arial', 16, 'bold'),  # Größere, fettere Schrift
            padx=20,      # Mehr Innenabstand links/rechts
            pady=10,      # Mehr Innenabstand oben/unten
            relief=tk.RAISED,
            borderwidth=3
        )
        execute_btn.pack(side=tk.LEFT, padx=5)

        ttk.Button(exec_frame, text="Beenden", command=self.root.quit).pack(side=tk.RIGHT, padx=5)

        # ===== Ausgabe =====
        output_frame = ttk.LabelFrame(main_frame, text="Ausgabe & Fortschritt", padding=15)
        output_frame.pack(fill=tk.BOTH, expand=True)

        # Textausgabe
        self.output_text = tk.Text(
            output_frame,
            wrap=tk.WORD,
            state=tk.DISABLED,
            font=('Courier', 10),
            bg='#f5f5f5',
            padx=5,
            pady=5
        )
        self.output_text.pack(fill=tk.BOTH, expand=True)

        # Scrollbar
        scrollbar = ttk.Scrollbar(output_frame, command=self.output_text.yview)
        scrollbar.pack(side=tk.RIGHT, fill=tk.Y)
        self.output_text.config(yscrollcommand=scrollbar.set)

        # Fortschrittsbalken
        self.progress_frame = ttk.Frame(output_frame)
        self.progress_frame.pack(fill=tk.X, pady=5)

        self.progress_label = ttk.Label(self.progress_frame, text="Fortschritt: 0%")
        self.progress_label.pack(side=tk.LEFT)

        self.progress = ttk.Progressbar(
            self.progress_frame,
            variable=self.progress_var,
            mode='determinate',
            length=500
        )
        self.progress.pack(side=tk.LEFT, padx=5, fill=tk.X, expand=True)

        # Statusleiste
        ttk.Label(main_frame, textvariable=self.status_var, relief=tk.SUNKEN, anchor=tk.W).pack(fill=tk.X, pady=(5,0))

    def browse_source(self):
        directory = filedialog.askdirectory(title="Quelle-Verzeichnis auswählen")
        if directory:
            self.source_var.set(directory)

    def browse_destination(self):
        directory = filedialog.askdirectory(title="Ziel-Verzeichnis auswählen")
        if directory:
            self.destination_var.set(directory)

    def test_rsync(self):
        rsync_path = self.rsync_path_var.get()
        self.status_var.set(f"Teste rsync unter {rsync_path}...")

        try:
            result = subprocess.run(
                [rsync_path, "--version"],
                capture_output=True,
                text=True,
                timeout=5
            )

            if result.returncode == 0:
                version_line = result.stdout.splitlines()[0]
                messagebox.showinfo(
                    "rsync Test erfolgreich",
                    f"rsync funktioniert!\n\nVersion: {version_line}\nPfad: {rsync_path}"
                )
            else:
                messagebox.showerror(
                    "rsync Fehler",
                    f"rsync existiert, aber hat einen Fehler zurückgegeben:\n\n{result.stderr}"
                )
        except FileNotFoundError:
            messagebox.showerror(
                "rsync nicht gefunden",
                f"rsync wurde nicht gefunden unter:\n{rsync_path}\n\n"
                "Mögliche Lösungen:\n"
                "1. Installieren Sie rsync über Homebrew: 'brew install rsync'\n"
                "2. Geben Sie den korrekten Pfad zu rsync an"
            )
        except Exception as e:
            messagebox.showerror(
                "Fehler",
                f"Fehler beim Testen von rsync:\n{str(e)}"
            )
        finally:
            self.status_var.set("Bereit")

    def update_mode_description(self):
        mode = self.mode_var.get()
        descriptions = {
            "dry_run": "Führt einen Testlauf aus und zeigt an, was kopiert/gelöscht würde, ohne es tatsächlich zu tun. Ideal zur Überprüfung der Änderungen.",
            "real_run": "Führt die tatsächliche Kopie aus. Behält Dateien im Ziel, die nicht in der Quelle sind. Schnellste Methode für lokale Backups.",
            "delete_run": "Führt die Kopie aus und löscht Dateien im Ziel, die nicht in der Quelle existieren. Erstellt eine exakte Kopie der Quelle."
        }
        self.mode_desc_var.set(descriptions.get(mode, "Wählen Sie einen Modus aus"))

    def execute_rsync(self):
        source = self.source_var.get()
        destination = self.destination_var.get()
        rsync_path = self.rsync_path_var.get()
        mode = self.mode_var.get()

        # Validierung
        if not source or not destination:
            messagebox.showerror("Fehler", "Bitte wählen Sie sowohl Quelle als auch Ziel aus.")
            return

        if not os.path.isdir(source):
            messagebox.showerror("Fehler", f"Die Quelle ist kein gültiges Verzeichnis:\n{source}")
            return

        if not os.path.exists(rsync_path):
            messagebox.showerror(
                "Fehler",
                f"Der angegebene rsync-Pfad existiert nicht:\n{rsync_path}\n\n"
                "Bitte korrigieren Sie den Pfad oder testen Sie die Verbindung."
            )
            return

        # Modus-spezifische Warnungen
        if mode == "delete_run":
            confirm = messagebox.askyesno(
                "⚠️ WICHTIG: Löschvorgang",
                "Sie haben den Modus 'Mit --delete' ausgewählt!\n\n"
                "Dies wird ALLE Dateien und Ordner im Ziel löschen, die nicht in der Quelle existieren.\n\n"
                "Möchten Sie fortfahren?",
                icon=messagebox.WARNING
            )
            if not confirm:
                return

        # Bestätigungsdialog
        mode_names = {
            "dry_run": "Dry-Run (Testlauf)",
            "real_run": "Echter Lauf (ohne --delete)",
            "delete_run": "Mit --delete (exakte Kopie)"
        }

        confirm = messagebox.askyesno(
            "Bestätigung",
            f"Möchten Sie rsync mit folgenden Einstellungen ausführen?\n\n"
            f"📁 Quelle: {source}\n"
            f"📁 Ziel: {destination}\n"
            f"🔧 rsync Pfad: {rsync_path}\n"
            f"🔄 Modus: {mode_names[mode]}\n\n"
            "ACHTUNG: Überprüfen Sie die Einstellungen sorgfältig!",
            icon=messagebox.QUESTION
        )

        if not confirm:
            return

        # rsync-Befehl zusammenstellen
        cmd = [rsync_path]

        if mode == "dry_run":
            cmd.extend(["-aPn", "--stats", "--inplace"])
        elif mode == "real_run":
            cmd.extend(["-aP", "--stats", "--inplace"])
        elif mode == "delete_run":
            cmd.extend(["-aP", "--stats", "--inplace", "--delete"])

        cmd.extend([source + "/", destination + "/"])

        # Ausgabe zurücksetzen
        self.output_text.config(state=tk.NORMAL)
        self.output_text.delete(1.0, tk.END)
        self.output_text.insert(tk.END, f"Befehl: {' '.join(cmd)}\n\n")
        self.output_text.config(state=tk.DISABLED)
        self.progress_var.set(0)
        self.status_var.set("rsync wird ausgeführt...")

        # rsync im Hintergrund ausführen
        threading.Thread(
            target=self.run_rsync,
            args=(cmd,),
            daemon=True
        ).start()

    def run_rsync(self, cmd):
        try:
            # Prozess starten
            process = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
                universal_newlines=True
            )

            # Fortschrittsverfolgung
            for line in process.stdout:
                # In GUI-Thread ausgeben
                self.root.after(0, self.append_output, line)
                self.update_progress(line)

            # Prozess beenden
            return_code = process.wait()

            # Abschlussmeldung
            if return_code == 0:
                self.root.after(0, self.append_output, "\n\n✅ rsync erfolgreich abgeschlossen!\n")
                self.root.after(0, self.status_var.set, "Fertig: rsync erfolgreich")
            else:
                self.root.after(0, self.append_output, f"\n\n❌ rsync beendet mit Fehlercode {return_code}!\n")
                self.root.after(0, self.status_var.set, f"Fehler: rsync beendete mit Code {return_code}")

        except Exception as e:
            error_msg = f"\n\n🚨 Schwerwiegender Fehler: {str(e)}\n"
            self.root.after(0, self.append_output, error_msg)
            self.root.after(0, self.status_var.set, "Fehler aufgetreten")

    def update_progress(self, line):
        """Aktualisiert den Fortschrittsbalken basierend auf der rsync-Ausgabe"""
        try:
            # Prozentuale Fortschrittsangabe finden
            percent_match = re.search(r'(\d+)%', line)
            if percent_match:
                percent = float(percent_match.group(1))
                self.root.after(0, self.progress_var.set, percent)
                self.root.after(0, self.progress_label.config, text=f"Fortschritt: {percent}%")

            # Dateigröße und Geschwindigkeit anzeigen
            size_match = re.search(r'(\d+\.?\d*\w+)/s', line)
            if size_match:
                speed = size_match.group(1)
                self.root.after(0, self.status_var.set, f"Laufend... Geschwindigkeit: {speed}")

        except Exception:
            pass

    def append_output(self, text):
        """Fügt Text zur Ausgabe hinzu"""
        self.output_text.config(state=tk.NORMAL)
        self.output_text.insert(tk.END, text)
        self.output_text.see(tk.END)
        self.output_text.config(state=tk.DISABLED)

if __name__ == "__main__":
    root = tk.Tk()
    app = RsyncGUI(root)
    root.mainloop()
