import android.graphics.Bitmap;
import android.media.MediaDataSource;
import android.media.MediaMetadataRetriever;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileDescriptor;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.RandomAccessFile;
import java.lang.reflect.Method;
import java.util.Arrays;

/** Asks Android for the still picture of each video in a folder, as a gallery does for its thumbnails. */
public class StillTest {
    static String mediaserver() throws Exception {
        Process p = Runtime.getRuntime().exec(new String[] {"pidof", "mediaserver"});
        try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
            String s = r.readLine();
            return s == null ? "" : s.trim();
        }
    }

    /** setDataSource(path) wants to know which app calls it, and this is none: the native method behind it. */
    static void open(MediaMetadataRetriever r, File f) throws Exception {
        Method m;
        try {
            m = MediaMetadataRetriever.class.getDeclaredMethod("_setDataSource", FileDescriptor.class, long.class, long.class);
            m.setAccessible(true);
        } catch (ReflectiveOperationException e) {
            r.setDataSource(new Source(f));
            return;
        }
        try (FileInputStream in = new FileInputStream(f)) {
            m.invoke(r, in.getFD(), 0L, f.length());
        }
    }

    static class Source extends MediaDataSource {
        final RandomAccessFile file;

        Source(File f) throws IOException {
            file = new RandomAccessFile(f, "r");
        }

        @Override
        public synchronized int readAt(long position, byte[] buffer, int offset, int size) throws IOException {
            if (position >= file.length()) return -1;
            file.seek(position);
            return file.read(buffer, offset, size);
        }

        @Override
        public long getSize() throws IOException {
            return file.length();
        }

        @Override
        public void close() throws IOException {
            file.close();
        }
    }

    public static void main(String[] args) throws Exception {
        File[] videos = new File(args[0]).listFiles();
        Arrays.sort(videos);
        int crashes = 0, missing = 0;
        for (File f : videos) {
            String before = mediaserver();
            for (int i = 0; before.isEmpty() && i < 50; i++) {
                Thread.sleep(200);
                before = mediaserver();
            }
            String result;
            long t = System.nanoTime();
            MediaMetadataRetriever r = new MediaMetadataRetriever();
            try {
                open(r, f);
                Bitmap b = r.getFrameAtTime();
                if (b == null) {
                    result = "no picture";
                    missing++;
                } else {
                    result = b.getWidth() + "x" + b.getHeight();
                    try (FileOutputStream o = new FileOutputStream(new File(args[1], f.getName() + ".png"))) {
                        b.copy(Bitmap.Config.ARGB_8888, false).compress(Bitmap.CompressFormat.PNG, 100, o);
                    }
                }
            } catch (Exception e) {
                Throwable cause = e.getCause() == null ? e : e.getCause();
                result = "no picture: " + cause;
                missing++;
            }
            long ms = (System.nanoTime() - t) / 1000000;
            try {
                r.release();
            } catch (Exception e) {
                // its service is gone
            }
            Thread.sleep(300);
            boolean crash = !mediaserver().equals(before);
            if (crash) crashes++;
            System.out.println(String.format("%-28s %-12s %5d ms%s", f.getName(), result, ms, crash ? "  CRASH" : ""));
        }
        System.out.println(videos.length + " videos, " + missing + " without a picture, " + crashes + " crashes of the media service");
        System.exit(0);
    }
}
