// Independently check the same pinned Android SDK apksig verifier result.
// The verbose CLI can print only the latest V3.0 signer even after rotation.
import com.android.apksig.ApkVerifier;
import java.io.File;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.HexFormat;
import java.util.ArrayList;
import java.util.Collections;
import javax.naming.ldap.LdapName;
import javax.security.auth.x500.X500Principal;

class AndroidLaunchSigner {
    private static final String DEBUG_DN = "CN=Android Debug,O=Android,C=US";
    private static final String AGP_DEBUG_DN = "C=US,O=Android,CN=Android Debug";

    private static void require(boolean ok, String message) {
        if (!ok) throw new IllegalArgumentException(message);
    }

    private static String fingerprint(X509Certificate cert) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert.getEncoded()));
    }

    private static String debugSubject(X509Certificate cert) throws Exception {
        // Exact AGP9.3.1 createDebugStore emits the reversed RFC2253 order
        // from its BouncyCastle X500Name; keytool emits the original.
        // Parse actual DER via X500Principal/LdapName. Do not match a
        // substring, lowercase, sort arbitrary RDNs, or accept extra fields.
        String name = cert.getSubjectX500Principal().getName(X500Principal.RFC2253);
        var rdns = new LdapName(name).getRdns();
        require(rdns.size() == 3, "Expected three singleton Android Debug RDNs");
        var fields = new ArrayList<String>();
        for (var rdn : rdns) {
            require(rdn.size() == 1 && rdn.getValue() instanceof String,
                    "Expected singleton string Android Debug RDN");
            String type = rdn.getType();
            String value = (String) rdn.getValue();
            require((type.equals("CN") && value.equals("Android Debug")) ||
                    (type.equals("O") && value.equals("Android")) ||
                    (type.equals("C") && value.equals("US")),
                    "Unexpected Android Debug RDN type or value");
            fields.add(type + "=" + value);
        }
        // LdapName.getRdns() returns least-significant-first order.
        Collections.reverse(fields);
        String actual = String.join(",", fields);
        require(actual.equals(name) && (actual.equals(DEBUG_DN) || actual.equals(AGP_DEBUG_DN)),
                "Unexpected Android Debug RDN ordering or duplicate field");
        return actual;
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
        String subject = debugSubject(cert);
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
        // Only the public cert SHA and proved exact known subject are returned
        // to the receipt, both cross-checked against the successful CLI.
        System.out.println(sha);
        System.out.println(subject);
    }
}
