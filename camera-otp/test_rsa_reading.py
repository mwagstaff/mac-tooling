"""Check RSA code extraction from OCR text without a camera.

The cases are real Vision readings of the RSA app (Dec 2026 layout), which shows
a countdown left of the code and a copy button right of it.
"""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).with_name("camera_otp.swift").read_text()
reader = "enum RSACode {" + source.split("enum RSACode {", 1)[1].split("/// The RSA app shows", 1)[0]
tests = r'''
func check(_ text: String, _ expected: String?) {
    precondition(RSACode.code(in: text) == expected, "\(text) -> \(String(describing: RSACode.code(in: text)))")
}
check("716 394", "716394")
check("716394", "716394")
check("012 345", "012345")          // leading zero kept
check("716 3940", "716394")         // copy icon read as 0
check("32 716 3940", "716394")      // countdown + icon
check("32716 394", "716394")        // countdown glued on
check("716 394•", "716394")
check("C, 716 394-", "716394")
check("C, 716394", "716394")
check("1* 716 394", "716394")
check("rn394", nil)                 // too blurry: never guess
check("22294", nil)
check("22:29", nil)
check("SecurID OTP Credential 1", nil)
check("7163940", nil)               // unspaced: only an exact six digits
check("716 39401", nil)             // more than one stray digit
precondition(RSACode.half("716", right: false) == "716")
precondition(RSACode.half("3940", right: true) == "394")
precondition(RSACode.half("394•", right: true) == "394")
precondition(RSACode.half("39401", right: true) == nil)
precondition(RSACode.half("32", right: false) == nil)
print("RSA code reading checks passed")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory)
    (path / "main.swift").write_text("import Foundation\n" + reader + tests)
    subprocess.run(["swiftc", str(path / "main.swift"), "-o", str(path / "test")], check=True)
    subprocess.run([str(path / "test")], check=True)
