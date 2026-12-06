using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace RazerSynapseRepair
{
    public class MainForm : Form
    {
        private Panel headerPanel;
        private Label lblTitle;
        private Label lblSubtitle;

        private TableLayoutPanel statusPanel;
        private Label lblSynapseVal;
        private Label lblAudioVal;
        private Label lblUpdateVal;
        private Label lblAutostartVal;

        private FlowLayoutPanel buttonPanel;
        private Button btnRepair;
        private Button btnStatus;
        private Button btnEnableUpdates;
        private Button btnRollback;
        private Button btnLogs;
        private Button btnBackups;

        private ProgressBar progressBar;
        private Label lblProgressStatus;

        private TextBox txtLog;

        private string baseDir;
        private string modulesDir;
        private string backupsDir;
        private string logsDir;

        private bool isExecuting = false;
        private Process currentProc = null;

        [STAThread]
        public static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }

        public MainForm()
        {
            InitializeComponent();
            ResolvePaths();
            this.Shown += async (s, e) => { await RunOperationAsync("Status", false); };
        }

        private void ResolvePaths()
        {
            baseDir = AppDomain.CurrentDomain.BaseDirectory;
            modulesDir = Path.Combine(baseDir, "modules");
            if (!Directory.Exists(modulesDir))
            {
                string parentModules = Path.GetFullPath(Path.Combine(baseDir, "..", "modules"));
                if (Directory.Exists(parentModules))
                {
                    modulesDir = parentModules;
                }
                else
                {
                    string grandParentModules = Path.GetFullPath(Path.Combine(baseDir, "..", "..", "modules"));
                    if (Directory.Exists(grandParentModules))
                    {
                        modulesDir = grandParentModules;
                    }
                }
            }
            backupsDir = Path.Combine(baseDir, "backups");
            logsDir = Path.Combine(baseDir, "logs");

            bool isWritable = false;
            try
            {
                if (!Directory.Exists(logsDir))
                {
                    Directory.CreateDirectory(logsDir);
                }
                string testFile = Path.Combine(logsDir, ".probe_" + Guid.NewGuid().ToString("N"));
                File.WriteAllText(testFile, "test");
                if (File.Exists(testFile))
                {
                    File.Delete(testFile);
                    isWritable = true;
                }
            }
            catch
            {
                isWritable = false;
            }

            if (!isWritable)
            {
                string commonData = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
                string persistentFallback = Path.Combine(commonData, "Razer", "SynapseRepair");
                logsDir = Path.Combine(persistentFallback, "logs");
                backupsDir = Path.Combine(persistentFallback, "backups");
                try
                {
                    if (!Directory.Exists(logsDir)) Directory.CreateDirectory(logsDir);
                    if (!Directory.Exists(backupsDir)) Directory.CreateDirectory(backupsDir);
                }
                catch {}
            }
        }

        private void InitializeComponent()
        {
            this.Text = "Razer Synapse 4 – Repair Utility";
            this.Size = new Size(880, 720);
            this.MinimumSize = new Size(800, 600);
            this.StartPosition = FormStartPosition.CenterScreen;
            this.BackColor = Color.FromArgb(24, 24, 27);
            this.ForeColor = Color.White;
            this.Font = new Font("Segoe UI", 9.5f, FontStyle.Regular);

            // 1. Header Panel
            headerPanel = new Panel
            {
                Dock = DockStyle.Top,
                Height = 85,
                BackColor = Color.FromArgb(15, 15, 18),
                Padding = new Padding(20, 12, 20, 10)
            };

            lblTitle = new Label
            {
                Text = "Razer Synapse 4 Repair Utility",
                Font = new Font("Segoe UI", 16f, FontStyle.Bold),
                ForeColor = Color.FromArgb(0, 255, 128),
                AutoSize = true,
                Location = new Point(20, 12)
            };

            lblSubtitle = new Label
            {
                Text = "Automated Restoration for Audio Enhancements and Synapse Engine Update Protection",
                Font = new Font("Segoe UI", 9.5f, FontStyle.Regular),
                ForeColor = Color.FromArgb(160, 160, 170),
                AutoSize = true,
                Location = new Point(22, 45)
            };

            headerPanel.Controls.Add(lblTitle);
            headerPanel.Controls.Add(lblSubtitle);

            // 2. Status Dashboard Grid
            statusPanel = new TableLayoutPanel
            {
                Dock = DockStyle.Top,
                Height = 132,
                ColumnCount = 2,
                RowCount = 4,
                Padding = new Padding(20, 10, 20, 10),
                BackColor = Color.FromArgb(32, 32, 36)
            };
            statusPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 35f));
            statusPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 65f));

            AddStatusRow(0, "System & Synapse:", out lblSynapseVal);
            AddStatusRow(1, "Audio & THX Spatial Audio:", out lblAudioVal);
            AddStatusRow(2, "Automatic Update Protection:", out lblUpdateVal);
            AddStatusRow(3, "Synapse Autostart Preference:", out lblAutostartVal);

            // 3. Action Buttons Panel
            buttonPanel = new FlowLayoutPanel
            {
                Dock = DockStyle.Top,
                Height = 65,
                Padding = new Padding(20, 10, 20, 10),
                BackColor = Color.FromArgb(24, 24, 27)
            };

            btnRepair = CreateButton("Repair Synapse", Color.FromArgb(0, 180, 90), Color.Black, new Size(160, 42), true);
            btnRepair.Click += async (s, e) => { await PromptAndRunRepairAsync(); };

            btnStatus = CreateButton("Check Status", Color.FromArgb(50, 50, 60), Color.White, new Size(120, 42), false);
            btnStatus.Click += async (s, e) => { await RunOperationAsync("Status", false); };

            btnEnableUpdates = CreateButton("Enable Auto-Updates", Color.FromArgb(50, 50, 60), Color.White, new Size(160, 42), false);
            btnEnableUpdates.Click += async (s, e) => { await RunOperationAsync("EnableUpdates", true); };

            btnRollback = CreateButton("Advanced Recovery...", Color.FromArgb(70, 50, 50), Color.FromArgb(255, 180, 180), new Size(165, 42), false);
            btnRollback.Click += async (s, e) => { await PromptAndRunRollbackAsync(); };

            btnLogs = CreateButton("View Logs", Color.FromArgb(40, 40, 48), Color.LightGray, new Size(100, 42), false);
            btnLogs.Click += (s, e) => { OpenFolder(logsDir); };

            btnBackups = CreateButton("Open Backups", Color.FromArgb(40, 40, 48), Color.LightGray, new Size(115, 42), false);
            btnBackups.Click += (s, e) => { OpenFolder(backupsDir); };

            buttonPanel.Controls.AddRange(new Control[] { btnRepair, btnStatus, btnEnableUpdates, btnRollback, btnLogs, btnBackups });

            // 4. Progress Bar & Progress Label
            Panel progressPanel = new Panel
            {
                Dock = DockStyle.Top,
                Height = 50,
                Padding = new Padding(20, 5, 20, 5),
                BackColor = Color.FromArgb(24, 24, 27)
            };

            lblProgressStatus = new Label
            {
                Dock = DockStyle.Top,
                Height = 22,
                Text = "Ready. Click 'Repair Synapse' to run automated repair.",
                ForeColor = Color.FromArgb(200, 200, 210)
            };

            progressBar = new ProgressBar
            {
                Dock = DockStyle.Bottom,
                Height = 16,
                Style = ProgressBarStyle.Continuous,
                Value = 0
            };

            progressPanel.Controls.Add(lblProgressStatus);
            progressPanel.Controls.Add(progressBar);

            // 5. Activity Log Console
            txtLog = new TextBox
            {
                Dock = DockStyle.Fill,
                Multiline = true,
                ReadOnly = true,
                ScrollBars = ScrollBars.Vertical,
                BackColor = Color.FromArgb(12, 12, 14),
                ForeColor = Color.FromArgb(220, 220, 230),
                Font = new Font("Consolas", 9.5f, FontStyle.Regular),
                Padding = new Padding(10)
            };

            // Assembly Form Layout
            this.Controls.Add(txtLog);
            this.Controls.Add(progressPanel);
            this.Controls.Add(buttonPanel);
            this.Controls.Add(statusPanel);
            this.Controls.Add(headerPanel);

            this.FormClosing += (s, e) =>
            {
                if (isExecuting)
                {
                    DialogResult dr = MessageBox.Show(this,
                        "A repair or configuration operation is currently in progress.\n\n" +
                        "Closing the application now may interrupt file or service operations.\n\n" +
                        "Are you sure you want to cancel and exit?",
                        "Operation in Progress",
                        MessageBoxButtons.YesNo,
                        MessageBoxIcon.Warning);

                    if (dr == DialogResult.No)
                    {
                        e.Cancel = true;
                        return;
                    }
                    try
                    {
                        if (currentProc != null && !currentProc.HasExited)
                        {
                            currentProc.Kill();
                        }
                    }
                    catch {}
                }
            };
        }

        private void AddStatusRow(int row, string labelText, out Label valLabel)
        {
            Label lbl = new Label
            {
                Text = labelText,
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(200, 200, 210),
                Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleLeft
            };

            valLabel = new Label
            {
                Text = "Detecting...",
                ForeColor = Color.Gray,
                Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleLeft
            };

            statusPanel.Controls.Add(lbl, 0, row);
            statusPanel.Controls.Add(valLabel, 1, row);
        }

        private Button CreateButton(string text, Color backColor, Color foreColor, Size size, bool bold)
        {
            Button btn = new Button
            {
                Text = text,
                BackColor = backColor,
                ForeColor = foreColor,
                Size = size,
                FlatStyle = FlatStyle.Flat,
                Cursor = Cursors.Hand,
                Font = new Font("Segoe UI", 9.5f, bold ? FontStyle.Bold : FontStyle.Regular)
            };
            btn.FlatAppearance.BorderSize = 0;
            return btn;
        }

        private void AppendLog(string text)
        {
            if (InvokeRequired)
            {
                Invoke(new Action<string>(AppendLog), text);
                return;
            }
            txtLog.AppendText(text + Environment.NewLine);
        }

        private void SetControlsEnabled(bool enabled)
        {
            btnRepair.Enabled = enabled;
            btnStatus.Enabled = enabled;
            btnEnableUpdates.Enabled = enabled;
            btnRollback.Enabled = enabled;
        }

        private void OpenFolder(string path)
        {
            if (Directory.Exists(path))
            {
                Process.Start("explorer.exe", "\"" + path + "\"");
            }
            else
            {
                MessageBox.Show(this, "Directory does not exist yet: " + path, "Information", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
        }

        private async Task PromptAndRunRepairAsync()
        {
            // 1. Check if Synapse / AppEngine is running
            Process[] procs = Process.GetProcessesByName("RazerAppEngine");
            if (procs.Length > 0)
            {
                DialogResult closeDr = MessageBox.Show(this,
                    "Razer Synapse (RazerAppEngine) is currently running.\n\n" +
                    "To ensure safe and atomic repair of cache files and audio configuration, please close Razer Synapse from the system tray.\n\n" +
                    "Would you like to proceed anyway?",
                    "Razer Synapse Running",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Warning);

                if (closeDr != DialogResult.Yes) return;
            }

            // 2. Pre-Repair Confirmation
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("The repair utility will perform the following operations:");
            sb.AppendLine();
            sb.AppendLine("1. Create a timestamped session backup of all targeted configurations.");
            sb.AppendLine("2. Restore audio enhancements (Disable_SysFx = 0) for detected Razer/THX audio devices.");
            sb.AppendLine("3. Apply surgical automatic update protection (neutralizing engine manifest).");
            sb.AppendLine("4. Preserve your existing Synapse autostart setting (no changes made).");
            sb.AppendLine("5. Perform complete post-repair verification.");
            sb.AppendLine();
            sb.AppendLine("Do you want to proceed with the repair?");

            DialogResult dr = MessageBox.Show(this, sb.ToString(), "Confirm Razer Synapse Repair", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (dr == DialogResult.Yes)
            {
                await RunOperationAsync("Repair", true);
            }
        }

        private async Task PromptAndRunRollbackAsync()
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("ADVANCED RECOVERY / ROLLBACK:");
            sb.AppendLine();
            sb.AppendLine("This operation restores the stock original Synapse Engine component from the verified master backup.");
            sb.AppendLine();
            sb.AppendLine("Safety Safeguards Enforced:");
            sb.AppendLine("  * Refuses if the installed Engine version is newer or unknown.");
            sb.AppendLine("  * Verifies master backup SHA-256 and metadata before restoring.");
            sb.AppendLine("  * Creates a timestamped pre-rollback backup of the current file.");
            sb.AppendLine();
            sb.AppendLine("Are you sure you want to execute Rollback?");

            DialogResult dr = MessageBox.Show(this, sb.ToString(), "Confirm Component Rollback", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            if (dr == DialogResult.Yes)
            {
                await RunOperationAsync("Rollback", true);
            }
        }

        private async Task RunOperationAsync(string action, bool showSummaryDialog)
        {
            SetControlsEnabled(false);
            isExecuting = true;
            progressBar.Style = ProgressBarStyle.Marquee;
            progressBar.MarqueeAnimationSpeed = 30;
            lblProgressStatus.Text = "Executing operation: " + action + "...";

            AppendLog("============================================================");
            AppendLog("   OPERATION STARTED: " + action.ToUpper());
            AppendLog("============================================================");

            string engineScript = Path.Combine(modulesDir, "RazerRepairEngine.ps1");
            if (!File.Exists(engineScript))
            {
                AppendLog("ERROR: Engine script not found at: " + engineScript);
                lblProgressStatus.Text = "Error: Module missing.";
                progressBar.Style = ProgressBarStyle.Continuous;
                progressBar.Value = 0;
                isExecuting = false;
                SetControlsEnabled(true);
                return;
            }

            string stdout = "";
            string stderr = "";
            int exitCode = -1;

            try
            {
                await Task.Run(() =>
                {
                    string args = string.Format("-NoProfile -ExecutionPolicy Bypass -File \"{0}\" -Action {1} -BackupDir \"{2}\"", engineScript, action, backupsDir);
                    ProcessStartInfo psi = new ProcessStartInfo
                    {
                        FileName = "powershell.exe",
                        Arguments = args,
                        RedirectStandardOutput = true,
                        RedirectStandardError = true,
                        UseShellExecute = false,
                        CreateNoWindow = true
                    };

                    using (Process proc = new Process { StartInfo = psi })
                    {
                        currentProc = proc;
                        proc.OutputDataReceived += (s, e) =>
                        {
                            if (!string.IsNullOrEmpty(e.Data))
                            {
                                AppendLog(e.Data);
                                stdout += e.Data + "\n";
                            }
                        };
                        proc.ErrorDataReceived += (s, e) =>
                        {
                            if (!string.IsNullOrEmpty(e.Data))
                            {
                                AppendLog("[ERROR] " + e.Data);
                                stderr += e.Data + "\n";
                            }
                        };

                        proc.Start();
                        proc.BeginOutputReadLine();
                        proc.BeginErrorReadLine();
                        proc.WaitForExit();
                        exitCode = proc.ExitCode;
                        currentProc = null;
                    }
                });

                progressBar.Style = ProgressBarStyle.Continuous;
                progressBar.Value = (exitCode == 0) ? 100 : 0;
                lblProgressStatus.Text = (exitCode == 0) 
                    ? string.Format("Operation {0} completed successfully.", action) 
                    : string.Format("Operation {0} finished with exit code {1}.", action, exitCode);

                // Refresh Status Dashboard
                await RefreshStatusDashboardAsync();

                if (showSummaryDialog)
                {
                    string summaryMsg = (exitCode == 0)
                        ? string.Format("Operation '{0}' completed successfully!\n\nReview the activity log below for step-by-step verification details.", action)
                        : string.Format("Operation '{0}' completed with warnings or errors (Exit code {1}).\n\nCheck the activity log for specific details.", action, exitCode);

                    MessageBox.Show(this, summaryMsg, "Razer Repair Utility", MessageBoxButtons.OK, (exitCode == 0) ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
                }
            }
            finally
            {
                isExecuting = false;
                SetControlsEnabled(true);
            }
        }

        private async Task RefreshStatusDashboardAsync()
        {
            string engineScript = Path.Combine(modulesDir, "RazerRepairEngine.ps1");
            if (!File.Exists(engineScript)) return;

            string jsonOutput = "";
            await Task.Run(() =>
            {
                string args = string.Format("-NoProfile -ExecutionPolicy Bypass -File \"{0}\" -Action Status -Json -BackupDir \"{1}\"", engineScript, backupsDir);
                ProcessStartInfo psi = new ProcessStartInfo
                {
                    FileName = "powershell.exe",
                    Arguments = args,
                    RedirectStandardOutput = true,
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                using (Process proc = Process.Start(psi))
                {
                    jsonOutput = proc.StandardOutput.ReadToEnd();
                    proc.WaitForExit();
                }
            });

            if (string.IsNullOrWhiteSpace(jsonOutput)) return;

            Action updateUi = () =>
            {
                try
                {
                    string synVer = ExtractJsonField(jsonOutput, "SynapseVersion");
                    string engVer = ExtractJsonField(jsonOutput, "EngineVersion");
                    string epFound = ExtractJsonField(jsonOutput, "AudioEndpointFound");
                    string epName = ExtractJsonField(jsonOutput, "AudioEndpointName");
                    string sysFx = ExtractJsonField(jsonOutput, "DisableSysFxFxProps");
                    string apoLoaded = ExtractJsonField(jsonOutput, "AudioApoLoaded");
                    string updStat = ExtractJsonField(jsonOutput, "UpdateProtection");
                    string autoDisabled = ExtractJsonField(jsonOutput, "AutostartDisabled");

                    lblSynapseVal.Text = string.Format("Synapse {0} (Engine: {1})", synVer, engVer);
                    lblSynapseVal.ForeColor = Color.White;

                    if (!epFound.Equals("true", StringComparison.OrdinalIgnoreCase))
                    {
                        lblAudioVal.Text = "No active Razer audio endpoint detected (Disconnected)";
                        lblAudioVal.ForeColor = Color.FromArgb(255, 180, 80);
                    }
                    else if (sysFx == "0" && apoLoaded.Equals("true", StringComparison.OrdinalIgnoreCase))
                    {
                        lblAudioVal.Text = string.Format("{0} (Disable_SysFx = 0, THX APO Loaded: True)", epName);
                        lblAudioVal.ForeColor = Color.FromArgb(0, 255, 128);
                    }
                    else if (sysFx == "0" && !apoLoaded.Equals("true", StringComparison.OrdinalIgnoreCase))
                    {
                        lblAudioVal.Text = string.Format("{0} (Disable_SysFx = 0, THX APO NOT LOADED - Check Drivers)", epName);
                        lblAudioVal.ForeColor = Color.FromArgb(255, 180, 80);
                    }
                    else
                    {
                        lblAudioVal.Text = string.Format("{0} (Disable_SysFx = {1} - Enhancements Bypassed)", epName, sysFx);
                        lblAudioVal.ForeColor = Color.FromArgb(255, 80, 80);
                    }

                    if (updStat == "PROTECTED")
                    {
                        lblUpdateVal.Text = "PROTECTED (Automatic Engine updates disabled)";
                        lblUpdateVal.ForeColor = Color.FromArgb(0, 255, 128);
                    }
                    else if (updStat == "UNPROTECTED")
                    {
                        lblUpdateVal.Text = "UNPROTECTED (Automatic Engine updates active)";
                        lblUpdateVal.ForeColor = Color.FromArgb(255, 200, 80);
                    }
                    else if (updStat == "UNSUPPORTED_VERSION" || updStat == "UNKNOWN_HASH")
                    {
                        lblUpdateVal.Text = "Not supported for this Synapse version (Skipped - 4.0.896.29 only)";
                        lblUpdateVal.ForeColor = Color.FromArgb(255, 180, 80);
                    }
                    else if (updStat == "AMBIGUOUS_COMPONENT" || updStat == "BACKUP_FAILED" || updStat == "LOCKED" || updStat == "INVALID_METADATA" || updStat == "CORRUPT_BACKUP" || updStat == "FAILED")
                    {
                        lblUpdateVal.Text = updStat + " (Update Protection Error - Check Log)";
                        lblUpdateVal.ForeColor = Color.FromArgb(255, 80, 80);
                    }
                    else
                    {
                        lblUpdateVal.Text = updStat;
                        lblUpdateVal.ForeColor = Color.FromArgb(255, 180, 80);
                    }

                    if (autoDisabled.Equals("true", StringComparison.OrdinalIgnoreCase))
                    {
                        lblAutostartVal.Text = "Disabled in Windows Startup (Preserved)";
                        lblAutostartVal.ForeColor = Color.FromArgb(0, 255, 128);
                    }
                    else
                    {
                        lblAutostartVal.Text = "Enabled in Windows Startup (Preserved)";
                        lblAutostartVal.ForeColor = Color.FromArgb(0, 255, 128);
                    }
                }
                catch (Exception ex)
                {
                    AppendLog("[UI WARN] Dashboard refresh parse warning: " + ex.Message);
                }
            };

            if (InvokeRequired) Invoke(updateUi);
            else updateUi();
        }

        private string ExtractJsonField(string json, string key)
        {
            string pattern = "\"" + key + "\":";
            int idx = json.IndexOf(pattern, StringComparison.OrdinalIgnoreCase);
            if (idx == -1) return "UNKNOWN";
            int valStart = idx + pattern.Length;
            while (valStart < json.Length && (json[valStart] == ' ' || json[valStart] == '\t')) valStart++;
            if (valStart >= json.Length) return "UNKNOWN";

            if (json[valStart] == '\"')
            {
                valStart++;
                int valEnd = json.IndexOf('\"', valStart);
                if (valEnd == -1) return "UNKNOWN";
                return json.Substring(valStart, valEnd - valStart);
            }
            else
            {
                int valEnd = valStart;
                while (valEnd < json.Length && json[valEnd] != ',' && json[valEnd] != '\r' && json[valEnd] != '\n' && json[valEnd] != '}')
                {
                    valEnd++;
                }
                return json.Substring(valStart, valEnd - valStart).Trim();
            }
        }
    }
}
