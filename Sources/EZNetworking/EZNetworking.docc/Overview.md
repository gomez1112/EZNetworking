# ``EZNetworking``

Welcome to the EZNetworking Swift package documentation.

@Metadata {
    @PageImage(
               purpose: icon,
               source: "networkIconImage",
               alt: "An icon representing a network.")
    @PageColor(purple)
}

## Overview

EZNetworking is a lightweight networking library for Swift, providing simple and intuitive APIs for making network requests and handling responses.

The package enables Swift's `NonisolatedNonsendingByDefault` mode for the library and its tests. Its async client methods inherit the caller's actor isolation rather than implicitly moving non-`Sendable` results to a different executor.

## Featured

@Links(visualStyle: detailedGrid) {
    - <doc:GettingStarted>
    - <doc:EZNetworkingSample>
}

## Topics

### Core Features
- ``Client``
- ``APIError``
- ``GenericAPIRequest``
- ``APIRequest``

### Extended Features
- ``HTTPMethod``
- ``NetworkService``
- ``HTTPDownloader``
