// Bytes per program, from the events Windows' own Resource Monitor reads. Totals since the start, one file, every 5 seconds.
using System.Collections.Concurrent; using System.Diagnostics; using System.Net;
using Microsoft.Diagnostics.Tracing.Parsers; using Microsoft.Diagnostics.Tracing.Session;
var sum = new ConcurrentDictionary<(string, string), long[]>(); var names = new ConcurrentDictionary<int, string>();
string Name(int pid) => names.GetOrAdd(pid, p => { try { return Process.GetProcessById(p).ProcessName; } catch { return "pid" + p; } });
void Add(int pid, IPAddress a, IPAddress b, int size, int way) {
  bool local = IPAddress.IsLoopback(a) || IPAddress.IsLoopback(b) || a.Equals(b);
  var t = sum.GetOrAdd((Name(pid), local ? "local" : "net"), _ => new long[2]); Interlocked.Add(ref t[way], size); }
using var s = new TraceEventSession(KernelTraceEventParser.KernelSessionName) { BufferSizeMB = 256 };
s.EnableKernelProvider(KernelTraceEventParser.Keywords.NetworkTCPIP | KernelTraceEventParser.Keywords.Process);
var k = s.Source.Kernel;
k.ProcessStart += d => names[d.ProcessID] = d.ProcessName;
k.TcpIpRecv += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 0); k.TcpIpRecvIPV6 += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 0);
k.TcpIpSend += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 1); k.TcpIpSendIPV6 += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 1);
k.UdpIpRecv += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 0); k.UdpIpRecvIPV6 += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 0);
k.UdpIpSend += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 1); k.UdpIpSendIPV6 += d => Add(d.ProcessID, d.saddr, d.daddr, d.size, 1);
_ = Task.Run(async () => { while (true) { await Task.Delay(5000);
  try { File.WriteAllLines(args[0] + ".new", sum.OrderByDescending(x => x.Value.Sum()).Select(x => $"{x.Key.Item1}\t{x.Key.Item2}\t{x.Value[0]}\t{x.Value[1]}").Prepend($"lost\t{s.EventsLost}"));
        File.Move(args[0] + ".new", args[0], true); } catch { } } });
s.Source.Process();
