import Foundation
import CoreLocation

final class GPXCoordinateParser: NSObject, XMLParserDelegate {
    private(set) var coordinates: [CLLocationCoordinate2D] = []

    static func parse(_ data: Data) -> [CLLocationCoordinate2D] {
        let parserDelegate = GPXCoordinateParser()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        guard parser.parse() else { return [] }
        return parserDelegate.coordinates
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName == "trkpt",
              let latitude = attributeDict["lat"].flatMap(Double.init),
              let longitude = attributeDict["lon"].flatMap(Double.init),
              (-90...90).contains(latitude),
              (-180...180).contains(longitude) else { return }
        coordinates.append(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
    }
}
