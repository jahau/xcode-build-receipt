import Foundation
import XcodeBuildReceipt

let tool = CommandLineTool(
    stdout: { FileHandle.standardOutput.write($0) },
    stderr: { FileHandle.standardError.write(Data($0.utf8)) }
)
exit(tool.run(Array(CommandLine.arguments.dropFirst())))
