set -eu
d=Vendor/SwiftTerm
swiftc -module-cache-path "$PWD/.cache" "$d"/Sources/SwiftTermBuildInfoGenerator/*.swift -o .native/termgen
.native/termgen "$PWD/$d" .native/BuildInfo.swift .native/TermInfo.swift
find "$d/Sources/SwiftTerm" -name '*.swift' > .native/term.list
swiftc -j 4 -target arm64-apple-macos26.0 -module-cache-path "$PWD/.cache" -emit-library -static -emit-module -module-name SwiftTerm -emit-module-path .native/SwiftTerm.swiftmodule .native/BuildInfo.swift .native/TermInfo.swift @.native/term.list -o .native/libSwiftTerm.a
