import Foundation

@objc(MyFanHelperXPCProtocol)
public protocol MyFanHelperXPCProtocol {
    func runCommand(_ commandData: Data, withReply reply: @escaping (Data) -> Void)
}
