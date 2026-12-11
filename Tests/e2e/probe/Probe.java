// Java test probe, run with the JetBrains Runtime. Usage: java Probe.java <log file> <x> <y> <w> <h>
import java.awt.event.*;
import java.io.*;
import javax.swing.*;

public class Probe {
    public static void main(String[] args) throws IOException {
        var log = new PrintStream(new FileOutputStream(args[0]), true);
        SwingUtilities.invokeLater(() -> {
            var frame = new JFrame("J1");
            frame.setBounds(Integer.parseInt(args[1]), Integer.parseInt(args[2]),
                            Integer.parseInt(args[3]), Integer.parseInt(args[4]));
            var panel = new JPanel();
            panel.addMouseListener(new MouseAdapter() {
                @Override public void mousePressed(MouseEvent e) { log.println("mouseDown J1"); }
            });
            panel.addMouseWheelListener(e ->
                log.println("scroll J1 " + e.getPreciseWheelRotation() + " 0 1 " + e.getWhen() / 1000.0));
            frame.add(panel);
            frame.setVisible(true);
            log.println("window J1 0");
        });
    }
}
