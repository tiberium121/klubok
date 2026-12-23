// Writes the line that opens Klubok with Windows, the way the app does.
class Run {
    public static void main(String[] args) throws Exception {
        String value = "\\\"" + args[0] + "\\\" --background";
        var p = new ProcessBuilder("reg.exe", "add", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run", "/v", "Klubok", "/t", "REG_SZ", "/d", value, "/f").inheritIO().start();
        System.exit(p.waitFor());
    }
}
