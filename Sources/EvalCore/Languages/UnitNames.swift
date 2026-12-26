/// The name of a unit for one, and for several.
struct UnitName: Sendable {
    let singular: String
    let plural: String

    init(_ singular: String, _ plural: String) {
        self.singular = singular
        self.plural = plural
    }
}

extension UnitCatalog {
    static let englishSymbols = [
        "jour": "day", "an": "yr", "tr": "rev", "tr/min": "rpm", "semaine": "week", "pouce": "inch", "nœud": "knot"
    ]
    static let spanishSymbols = [
        "jour": "día", "an": "año", "tr": "rev", "tr/min": "rpm", "semaine": "semana", "pouce": "pulgada", "nœud": "nudo",
        "tonne": "tonelada"
    ]

    static let englishPrefixes = [
        "da": "deca", "Q": "quetta", "R": "ronna", "Y": "yotta", "Z": "zetta", "E": "exa", "P": "peta", "T": "tera",
        "G": "giga", "M": "mega", "k": "kilo", "h": "hecto", "d": "deci", "c": "centi", "m": "milli", "µ": "micro",
        "u": "micro", "n": "nano", "p": "pico", "f": "femto", "a": "atto", "z": "zepto", "y": "yocto", "r": "ronto",
        "q": "quecto"
    ]

    static let spanishPrefixes = [
        "da": "deca", "Q": "quetta", "R": "ronna", "Y": "yotta", "Z": "zetta", "E": "exa", "P": "peta", "T": "tera",
        "G": "giga", "M": "mega", "k": "kilo", "h": "hecto", "d": "deci", "c": "centi", "m": "mili", "µ": "micro",
        "u": "micro", "n": "nano", "p": "pico", "f": "femto", "a": "atto", "z": "zepto", "y": "yocto", "r": "ronto",
        "q": "quecto"
    ]

    static let englishNames: [String: UnitName] = [
        "m": UnitName("Meter", "Meters"), "kg": UnitName("Kilogram", "Kilograms"), "g": UnitName("Gram", "Grams"),
        "s": UnitName("Second", "Seconds"), "A": UnitName("Ampere", "Amperes"), "K": UnitName("Kelvin", "Kelvins"),
        "°C": UnitName("Degree Celsius", "Degrees Celsius"), "°F": UnitName("Degree Fahrenheit", "Degrees Fahrenheit"),
        "mol": UnitName("Mole", "Moles"), "cd": UnitName("Candela", "Candelas"), "Hz": UnitName("Hertz", "Hertz"),
        "N": UnitName("Newton", "Newtons"), "Pa": UnitName("Pascal", "Pascals"), "J": UnitName("Joule", "Joules"),
        "W": UnitName("Watt", "Watts"), "C": UnitName("Coulomb", "Coulombs"), "V": UnitName("Volt", "Volts"),
        "F": UnitName("Farad", "Farads"), "Ω": UnitName("Ohm", "Ohms"), "S": UnitName("Siemens", "Siemens"),
        "Wb": UnitName("Weber", "Webers"), "T": UnitName("Tesla", "Teslas"), "H": UnitName("Henry", "Henries"),
        "lm": UnitName("Lumen", "Lumens"), "lx": UnitName("Lux", "Lux"), "Bq": UnitName("Becquerel", "Becquerels"),
        "Gy": UnitName("Gray", "Grays"), "Sv": UnitName("Sievert", "Sieverts"), "kat": UnitName("Katal", "Katals"),
        "rad": UnitName("Radian", "Radians"), "sr": UnitName("Steradian", "Steradians"), "deg": UnitName("Degree", "Degrees"),
        "min": UnitName("Minute", "Minutes"), "h": UnitName("Hour", "Hours"), "L": UnitName("Liter", "Liters"),
        "bar": UnitName("Bar", "Bars"), "eV": UnitName("Electronvolt", "Electronvolts"),
        "atm": UnitName("Standard atmosphere", "Standard atmospheres"), "Torr": UnitName("Torr", "Torr"),
        "mmHg": UnitName("Millimeter of mercury", "Millimeters of mercury"), "cal": UnitName("Calorie", "Calories"),
        "Wh": UnitName("Watt-hour", "Watt-hours"), "Ah": UnitName("Ampere-hour", "Ampere-hours"),
        "Å": UnitName("Angstrom", "Angstroms"), "ly": UnitName("Light-year", "Light-years"),
        "pc": UnitName("Parsec", "Parsecs"), "Da": UnitName("Dalton", "Daltons"), "jour": UnitName("Day", "Days"),
        "an": UnitName("Year", "Years"), "tr": UnitName("Revolution", "Revolutions"),
        "rpm": UnitName("Revolution per minute", "Revolutions per minute"), "%": UnitName("Percent", "Percent"),
        "ppm": UnitName("Part per million", "Parts per million"), "ft": UnitName("Foot", "Feet"),
        "mi": UnitName("Mile", "Miles"), "lb": UnitName("Pound", "Pounds"), "lbf": UnitName("Pound-force", "Pounds-force"),
        "semaine": UnitName("Week", "Weeks"), "tonne": UnitName("Metric ton", "Metric tons"),
        "oz": UnitName("Ounce", "Ounces"), "pouce": UnitName("Inch", "Inches"), "yd": UnitName("Yard", "Yards"),
        "ha": UnitName("Hectare", "Hectares"), "acre": UnitName("Acre", "Acres"),
        "mph": UnitName("Mile per hour", "Miles per hour"), "nœud": UnitName("Knot", "Knots")
    ]

    static let spanishNames: [String: UnitName] = [
        "m": UnitName("Metro", "Metros"), "kg": UnitName("Kilogramo", "Kilogramos"), "g": UnitName("Gramo", "Gramos"),
        "s": UnitName("Segundo", "Segundos"), "A": UnitName("Amperio", "Amperios"), "K": UnitName("Kelvin", "Kelvins"),
        "°C": UnitName("Grado Celsius", "Grados Celsius"), "°F": UnitName("Grado Fahrenheit", "Grados Fahrenheit"),
        "mol": UnitName("Mol", "Moles"), "cd": UnitName("Candela", "Candelas"), "Hz": UnitName("Hercio", "Hercios"),
        "N": UnitName("Newton", "Newtons"), "Pa": UnitName("Pascal", "Pascales"), "J": UnitName("Julio", "Julios"),
        "W": UnitName("Vatio", "Vatios"), "C": UnitName("Culombio", "Culombios"), "V": UnitName("Voltio", "Voltios"),
        "F": UnitName("Faradio", "Faradios"), "Ω": UnitName("Ohmio", "Ohmios"), "S": UnitName("Siemens", "Siemens"),
        "Wb": UnitName("Weber", "Webers"), "T": UnitName("Tesla", "Teslas"), "H": UnitName("Henrio", "Henrios"),
        "lm": UnitName("Lumen", "Lúmenes"), "lx": UnitName("Lux", "Lux"), "Bq": UnitName("Becquerel", "Becquereles"),
        "Gy": UnitName("Gray", "Grays"), "Sv": UnitName("Sievert", "Sieverts"), "kat": UnitName("Katal", "Katales"),
        "rad": UnitName("Radián", "Radianes"), "sr": UnitName("Estereorradián", "Estereorradianes"),
        "deg": UnitName("Grado", "Grados"), "min": UnitName("Minuto", "Minutos"), "h": UnitName("Hora", "Horas"),
        "L": UnitName("Litro", "Litros"), "bar": UnitName("Bar", "Bares"),
        "eV": UnitName("Electronvoltio", "Electronvoltios"), "atm": UnitName("Atmósfera normal", "Atmósferas normales"),
        "Torr": UnitName("Torr", "Torr"), "mmHg": UnitName("Milímetro de mercurio", "Milímetros de mercurio"),
        "cal": UnitName("Caloría", "Calorías"), "Wh": UnitName("Vatio hora", "Vatios hora"),
        "Ah": UnitName("Amperio hora", "Amperios hora"), "Å": UnitName("Ángstrom", "Ángstroms"),
        "ly": UnitName("Año luz", "Años luz"), "pc": UnitName("Pársec", "Pársecs"), "Da": UnitName("Dalton", "Daltons"),
        "jour": UnitName("Día", "Días"), "an": UnitName("Año", "Años"), "tr": UnitName("Revolución", "Revoluciones"),
        "rpm": UnitName("Revolución por minuto", "Revoluciones por minuto"), "%": UnitName("Por ciento", "Por ciento"),
        "ppm": UnitName("Parte por millón", "Partes por millón"), "ft": UnitName("Pie", "Pies"),
        "mi": UnitName("Milla", "Millas"), "lb": UnitName("Libra", "Libras"),
        "lbf": UnitName("Libra-fuerza", "Libras-fuerza"), "semaine": UnitName("Semana", "Semanas"),
        "tonne": UnitName("Tonelada", "Toneladas"), "oz": UnitName("Onza", "Onzas"),
        "pouce": UnitName("Pulgada", "Pulgadas"), "yd": UnitName("Yarda", "Yardas"),
        "ha": UnitName("Hectárea", "Hectáreas"), "acre": UnitName("Acre", "Acres"),
        "mph": UnitName("Milla por hora", "Millas por hora"), "nœud": UnitName("Nudo", "Nudos")
    ]
}
