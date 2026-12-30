# Dart calls these classes by name through JNI, so R8 sees no use of them in the app. Keep this list the same as the
# classes in tool/jnigen.dart.
-keep class uz.plugin.native_pdf_viewer.PdfViewerApi { public *; }
-keep interface uz.plugin.native_pdf_viewer.PdfOpenCallback { *; }
-keep interface uz.plugin.native_pdf_viewer.PdfRenderCallback { *; }
-keep interface uz.plugin.native_pdf_viewer.PdfTextCallback { *; }

# An optional decoder of PDFBox for JPEG 2000 images. PDFBox reads only the text here, so it is not needed.
-dontwarn com.gemalto.jp2.JP2Decoder
-dontwarn com.gemalto.jp2.JP2Encoder

# BouncyCastle is excluded from PDFBox; only its unused encryption handlers refer to it.
-dontwarn org.bouncycastle.**
