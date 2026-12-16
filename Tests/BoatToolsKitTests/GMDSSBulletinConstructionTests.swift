import Testing

// Deliberately NOT `@testable`: these tests exercise the bulletin models through
// the library's public surface, as a consumer such as Thoosa does.
import BoatToolsKit

@Test func constructsBulletinFromPublicInitialiser() {
	let bulletin = GMDSSBulletin(
		label: "WEST / HIGH SEAS FORECAST",
		lines: ["FQMQ54 LFPW 221754", "Weather bulletin on METAREA 3", "METEO-FRANCE Toulouse"])
	#expect(bulletin.label == "WEST / HIGH SEAS FORECAST")
	#expect(bulletin.lines.count == 3)
	#expect(bulletin.id == "WEST / HIGH SEAS FORECAST")  // identity derives from the label
	#expect(bulletin.header == "FQMQ54 LFPW 221754")
	#expect(bulletin.text == "FQMQ54 LFPW 221754\nWeather bulletin on METAREA 3\nMETEO-FRANCE Toulouse")
}

@Test func reportsNoHeaderForAnEmptyBulletin() {
	let bulletin = GMDSSBulletin(label: "EAST / HIGH SEAS FORECAST", lines: [])
	#expect(bulletin.header == nil)
	#expect(bulletin.text.isEmpty)
}

@Test func constructsForecastFromPublicInitialiser() {
	let forecast = GMDSSForecast(
		metarea: 3,
		title: "Bulletinset for METAREA 3",
		issued: "2026-06-22 17:57:41",
		bulletins: [
			GMDSSBulletin(label: "WEST / HIGH SEAS FORECAST", lines: ["FQMQ54 LFPW 221754"]),
			GMDSSBulletin(label: "EAST / HIGH SEAS FORECAST", lines: ["FQME26 LGAT 221400"]),
		])
	#expect(forecast.metarea == 3)
	#expect(forecast.title == "Bulletinset for METAREA 3")
	#expect(forecast.issued == "2026-06-22 17:57:41")
	#expect(forecast.bulletins.map(\.id) == ["WEST / HIGH SEAS FORECAST", "EAST / HIGH SEAS FORECAST"])
}
