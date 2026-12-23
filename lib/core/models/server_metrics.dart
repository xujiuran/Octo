class ServerMetrics {
  const ServerMetrics({
    required this.hostname,
    required this.uptime,
    required this.loadAvg,
    required this.cpuPercent,
    required this.memUsedMb,
    required this.memTotalMb,
    required this.diskUsedLabel,
    required this.diskTotalLabel,
    required this.diskPercent,
    required this.dockerRunning,
    required this.capturedAt,
    this.dockerTotal = 0,
    this.osName = '-',
    this.kernel = '-',
    this.arch = '-',
    this.cpuCores = 1,
    this.swapUsedMb = 0,
    this.swapTotalMb = 0,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.tcpEstablished = 0,
    this.processCount = 0,
    this.latencyMs = 0,
    this.topProcesses = const [],
  });

  final String hostname;
  final String uptime;
  final String loadAvg;
  final double cpuPercent;
  final int memUsedMb;
  final int memTotalMb;
  final String diskUsedLabel;
  final String diskTotalLabel;
  final double diskPercent;
  final int dockerRunning;
  final int dockerTotal;
  final DateTime capturedAt;

  final String osName;
  final String kernel;
  final String arch;
  final int cpuCores;
  final int swapUsedMb;
  final int swapTotalMb;
  final int rxBytes;
  final int txBytes;
  final int tcpEstablished;
  final int processCount;
  final int latencyMs;
  final List<String> topProcesses;

  double get memPercent =>
      memTotalMb > 0 ? (memUsedMb / memTotalMb).clamp(0.0, 1.0) : 0.0;

  double get swapPercent =>
      swapTotalMb > 0 ? (swapUsedMb / swapTotalMb).clamp(0.0, 1.0) : 0.0;

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var val = bytes.toDouble();
    var idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return '${val >= 100 ? val.toStringAsFixed(0) : val.toStringAsFixed(1)} ${units[idx]}';
  }
}
