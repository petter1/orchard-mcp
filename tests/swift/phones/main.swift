// Checks PhoneNumbers (compiled together with PhoneNumbers.swift). Synthetic numbers only.
var failures = 0
func check(_ got: String?, _ want: String?, _ label: String) {
    if got != want { print("FAIL \(label): got \(got ?? "nil"), want \(want ?? "nil")"); failures += 1 }
}
check(PhoneNumbers.international("079 123 45 67", countryCode: "41"), "+41 79 123 45 67", "national CH")
check(PhoneNumbers.international("0791234567", countryCode: "41"), "+41 79 123 45 67", "compact CH")
check(PhoneNumbers.international("0041 79 123 45 67", countryCode: "41"), "+41 79 123 45 67", "00 prefix CH")
check(PhoneNumbers.international("+41 (0)79 123 45 67", countryCode: "41"), "+41 79 123 45 67", "trunk marker")
check(PhoneNumbers.international("+41 79 123 45 67", countryCode: "41"), nil, "already international")
check(PhoneNumbers.international("+41791234567", countryCode: "41"), nil, "compact international left alone")
check(PhoneNumbers.international("0049 30 1234567", countryCode: "41"), "+49301234567", "00 prefix DE")
check(PhoneNumbers.international("030 1234567", countryCode: "49"), "+49301234567", "national DE")
check(PhoneNumbers.international("117", countryCode: "41"), nil, "short code")
check(PhoneNumbers.international("1234567", countryCode: "41"), nil, "no prefix")
check(PhoneNumbers.international("079 123 45 67 ext. 5", countryCode: "41"), nil, "letters")
check(PhoneNumbers.key("079 123 45 67"), PhoneNumbers.key("+41 79 123 45 67"), "key national vs international")
check(PhoneNumbers.key("0041 79 123 45 67"), "791234567", "key 00")
check(PhoneNumbers.key("+41 (0)79 123 45 67"), "791234567", "key trunk marker")
check(PhoneNumbers.key("117"), "117", "key short code")
check(PhoneNumbers.key("12"), nil, "key too short")
print(failures == 0 ? "OK" : "FAILED \(failures)")
