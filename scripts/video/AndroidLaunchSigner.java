// Independently check the same pinned Android SDK apksig verifier result.
// The verbose CLI can print only the latest V3.0 signer even after rotation.
import com.android.apksig.ApkVerifier;
import java.io.File;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.HexFormat;

class AndroidLaunchSigner {
    private static final String DEBUG_DN = "CN=Android Debug,O=Android,C=US";

    private static void require(boolean ok, String message) {
        if (!ok) throw new IllegalArgumentException(message);
    }

    private static String fingerprint(X509Certificate cert) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert.getEncoded()));
    }

    public static void main(String[] args) throws Exception {
        require(args.length == 1, "Expected one launch APK");
        var result = new ApkVerifier.Builder(new File(args[0])).build().verify();
        require(result.isVerified(), "APK signature does not verify");
        require(result.getSignerCertificates().size() == 1, "Expected exactly one current signer");
        require(result.getSigningCertificateLineage() == null &&
                !result.isVerifiedUsingV31Scheme() && !result.isVerifiedUsingV32Scheme(),
                "APK signing lineage or rotation is not allowed");
        var cert = result.getSignerCertificates().get(0);
        require(cert.getSubjectX500Principal().getName().equals(DEBUG_DN),
                "Expected Android Debug certificate subject");
        String sha = fingerprint(cert);
        if (result.isVerifiedUsingV1Scheme()) {
            var signers = result.getV1SchemeSigners();
            require(signers.size() == 1 && fingerprint(signers.get(0).getCertificate()).equals(sha),
                    "V1 signer mismatch");
        }
        if (result.isVerifiedUsingV2Scheme()) {
            var signers = result.getV2SchemeSigners();
            require(signers.size() == 1 && fingerprint(signers.get(0).getCertificate()).equals(sha),
                    "V2 signer mismatch");
        }
        if (result.isVerifiedUsingV3Scheme()) {
            var signers = result.getV3SchemeSigners();
            require(signers.size() == 1 &&
                    signers.get(0).getSigningCertificateLineage() == null &&
                    fingerprint(signers.get(0).getCertificate()).equals(sha),
                    "V3 signer or signing lineage mismatch");
        }
        // Only the public certificate SHA is returned to the Python receipt.
        System.out.println(sha);
    }
}
