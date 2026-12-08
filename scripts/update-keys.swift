// Makes a throwaway Ed25519 key pair for the update check (#97): the private seed in base64 (sign_update's
// --ed-key-file), the public key in base64 (SUPublicEDKey). Never the keychain. Usage: update-keys <private> <public>
import CryptoKit
import Foundation
let arguments = CommandLine.arguments
guard arguments.count == 3 else { FileHandle.standardError.write(Data("usage: update-keys <private file> <public file>\n".utf8)); exit(2) }
let key = Curve25519.Signing.PrivateKey()
FileManager.default.createFile(atPath: arguments[1], contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                               attributes: [.posixPermissions: 0o600])
try Data(key.publicKey.rawRepresentation.base64EncodedString().utf8).write(to: URL(fileURLWithPath: arguments[2]))
