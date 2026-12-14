import XCTest
@testable import SlowEditor

final class MembershipCardTests: XCTestCase {
    func testHeaderUsesVersionTwoFields() {
        let header = CardRegistry.node(for: "header")!
        XCTAssertEqual(header.fields["version"]?.int, 2)
        XCTAssertEqual(header.fields["style"]?.string, "dark")
        XCTAssertEqual(header.fields["buttonEnabled"], .bool(false))
        let edited = CardEditing.applying(["header": "Hello", "subheader": "There", "style": "image", "backgroundImageSrc": "https://cdn.example/h.jpg"], to: header)
        XCTAssertEqual(edited.fields["buttonEnabled"], .bool(false))
        XCTAssertEqual(CardEditing.display(of: edited).title, "Hello")
        XCTAssertEqual(CardEditing.display(of: edited).accent, "2 image")
    }

    func testSignupKeepsLabels() {
        let signup = CardEditing.signup(labels: ["vip", "news"], on: CardRegistry.node(for: "signup")!)
        guard case .array(let labels) = signup.fields["labels"] else { return XCTFail("labels missing") }
        XCTAssertEqual(labels, [.string("vip"), .string("news")])
        XCTAssertEqual(CardEditing.display(of: signup).detail, "vip, news")
        XCTAssertNil(signup.fields["children"])
    }

    func testProductCallToActionEmailAndPaywall() {
        let product = CardEditing.applying([
            "productTitle": "Book",
            "productDescription": "<p>A story</p>",
            "productButtonText": "Buy",
        ], to: CardRegistry.node(for: "product")!)
        XCTAssertEqual(CardEditing.display(of: product).title, "Book")
        XCTAssertEqual(CardEditing.display(of: product).detail, "A story")

        let action = CardEditing.applying(["textValue": "Read this", "buttonText": "Learn more"], to: CardRegistry.node(for: "call-to-action")!)
        XCTAssertEqual(CardEditing.display(of: action).title, "Read this")
        XCTAssertEqual(action.fields["showButton"], .bool(true))

        let email = CardEditing.applying(["html": "<p>Members</p>"], to: CardRegistry.node(for: "email")!)
        XCTAssertEqual(CardEditing.display(of: email).detail, "Members")
        let cta = CardRegistry.node(for: "email-cta")!
        XCTAssertEqual(cta.fields["segment"]?.string, "status:free")
        XCTAssertEqual(CardEditing.display(of: cta).accent, "status:free")

        let paywall = CardRegistry.node(for: "paywall")!
        XCTAssertFalse(paywall.isLocked)
        XCTAssertEqual(CardEditing.display(of: paywall).title, "Public preview")
        XCTAssertFalse(CardToolbar.controls(for: "paywall").canEdit)

        let transistor = CardEditing.applying(["accentColor": "#E1702F", "backgroundColor": "#111111"], to: CardRegistry.node(for: "transistor")!)
        XCTAssertEqual(transistor.fields["accentColor"]?.string, "#E1702F")
        XCTAssertEqual(CardEditing.display(of: transistor).title, "Transistor")
    }
}
