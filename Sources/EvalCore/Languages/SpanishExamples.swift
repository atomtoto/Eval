extension ExampleLibrary {
    static let spanishSheets: [ExampleSheet] = [
        ExampleSheet(id: "free-fall", title: "Caída libre", domain: .mechanics,
                     summary: "Distancia y velocidad tras 3 s de caída, con g.", source: """
            # Caída libre desde el reposo, sin rozamiento
            d = 0,5 * g * t²
            v = g * t
            t = 3 s

            d =
            v =
            # → km/h elige la unidad de visualización; el = final muestra el valor
            v → km/h =
            """),
        ExampleSheet(id: "kinetic-energy", title: "Energía cinética", domain: .mechanics,
                     summary: "Energía de una masa en movimiento.", source: """
            # Energía cinética
            E = 0,5 * m * v²
            m = 80 kg
            v = 5 m/s

            E =
            # La velocidad de la luz se reconoce
            c =
            """),
        ExampleSheet(id: "projectile", title: "Tiro parabólico", domain: .mechanics,
                     summary: "Alcance, altura y duración de un tiro inclinado.", source: """
            # Tiro parabólico desde el suelo, sin rozamiento
            v0 = 20 m/s
            theta = 45 deg
            alcance = v0² * sin(2 * theta) / g
            h_max = (v0 * sin(theta))² / (2 * g)
            duracion = 2 * v0 * sin(theta) / g

            alcance =
            h_max =
            duracion =
            """),
        ExampleSheet(id: "pendulum", title: "Péndulo simple", domain: .mechanics,
                     summary: "Periodo de las oscilaciones pequeñas.", source: """
            # Péndulo simple, oscilaciones pequeñas
            T = 2 * pi * sqrt(l / g)
            l = 1 m

            T =
            """),
        ExampleSheet(id: "spring", title: "Oscilador masa-resorte", domain: .mechanics,
                     summary: "Periodo y frecuencia de una masa unida a un resorte.", source: """
            # Oscilador masa-resorte
            T = 2 * pi * sqrt(m / k)
            f = 1 / T
            m = 0,5 kg
            # k declarada aquí sustituye a la constante de Boltzmann
            k = 200 N/m

            T =
            f → Hz =
            """),
        ExampleSheet(id: "relativity", title: "Dilatación del tiempo", domain: .mechanics,
                     summary: "Factor de Lorentz al 80 % de la velocidad de la luz.", source: """
            # Dilatación del tiempo al 80 % de c
            v = 0,8 * c
            gamma = 1 / sqrt(1 - v² / c²)

            gamma =
            v → km/s =
            """),
        ExampleSheet(id: "heater", title: "Radiador eléctrico", domain: .electricity,
                     summary: "Corriente, potencia y energía consumida en 2 h.", source: """
            # Radiador eléctrico
            U = 230 V
            R = 52,9 Ω
            I = U / R
            P = U * I
            E = P * 2 h

            I =
            P =
            E → kWh =
            """),
        ExampleSheet(id: "rc-circuit", title: "Circuito RC", domain: .electricity,
                     summary: "Constante de tiempo y tensión de un condensador que se carga.", source: """
            # Carga de un condensador (circuito RC)
            R = 10 kΩ
            C = 100 µF
            U0 = 12 V
            t = 1 s
            tau = R * C
            U_C = U0 * (1 - exp(-t / tau))

            tau =
            U_C =
            """),
        ExampleSheet(id: "coulomb", title: "Fuerza electrostática", domain: .electricity,
                     summary: "Fuerza entre dos cargas puntuales.", source: """
            # Fuerza electrostática entre dos cargas
            q1 = 2 µC
            q2 = -3 µC
            r = 5 cm
            F = k_e * q1 * q2 / r²

            # Un valor negativo indica atracción
            F =
            """),
        ExampleSheet(id: "lens", title: "Lente convergente", domain: .optics,
                     summary: "Posición y aumento de la imagen.", source: """
            # Imagen formada por una lente convergente
            f = 50 mm
            d_o = 2 m
            d_i = 1 / (1 / f - 1 / d_o)
            gamma = -d_i / d_o

            d_i =
            gamma =
            """),
        ExampleSheet(id: "young", title: "Doble rendija de Young", domain: .optics,
                     summary: "Interfranja de una figura de interferencia.", source: """
            # Interfranja de la doble rendija de Young
            lambda = 650 nm
            D = 2 m
            a = 0,1 mm
            i = lambda * D / a

            i → mm =
            """),
        ExampleSheet(id: "ideal-gas", title: "Gas ideal", domain: .thermodynamics,
                     summary: "Presión de un mol de gas en 24 L.", source: """
            # Presión de un gas ideal
            n = 1 mol
            T = 293,15 K
            V = 24 L
            p = n * R * T / V

            p → atm =
            """),
        ExampleSheet(id: "water-heating", title: "Calentar agua", domain: .thermodynamics,
                     summary: "Energía y duración para calentar 1,5 kg de agua 80 K.", source: """
            # Calentar agua, sin pérdidas
            m = 1,5 kg
            c_agua = 4180 J/kg/K
            ΔT = 80 K
            Q = m * c_agua * ΔT
            P = 2 kW
            duracion = Q / P

            Q → kJ =
            duracion → min =
            """),
        ExampleSheet(id: "black-body", title: "El Sol, cuerpo negro", domain: .thermodynamics,
                     summary: "Longitud de onda del máximo y exitancia del Sol.", source: """
            # El Sol como cuerpo negro
            T = 5772 K
            lambda_max = b_Wien / T
            M = sigma_SB * T⁴

            lambda_max → nm =
            M → W/m² =
            """),
        ExampleSheet(id: "electron", title: "Electrón acelerado", domain: .quantum,
                     summary: "Velocidad y longitud de onda de de Broglie a 100 V.", source: """
            # Electrón acelerado a 100 V
            U = 100 V
            v = sqrt(2 * e * U / m_e)
            lambda = h / (m_e * v)

            v → km/s =
            lambda → pm =
            """),
        ExampleSheet(id: "photoelectric", title: "Efecto fotoeléctrico", domain: .quantum,
                     summary: "Energía cinética de los electrones arrancados del sodio.", source: """
            # Efecto fotoeléctrico en el sodio
            W = 2,28 eV
            lambda = 400 nm
            E_c = h * c / lambda - W

            E_c → eV =
            """),
        ExampleSheet(id: "hydrogen", title: "Línea Hα", domain: .quantum,
                     summary: "Longitud de onda de la transición 3 → 2 del hidrógeno.", source: """
            # Línea Hα del hidrógeno (núcleo de masa infinita)
            E_3 = -E_h / (2 * 3²)
            E_2 = -E_h / (2 * 2²)
            lambda = h * c / (E_3 - E_2)

            lambda → nm =
            """),
        ExampleSheet(id: "light-energy", title: "Energía y luz", domain: .quantum,
                     summary: "Energía de un fotón de 550 nm.", source: """
            # Energía de un fotón
            E = h * c / lambda
            lambda = 550 nm

            E → eV =
            # h y c son constantes reconocidas
            c / lambda → THz =
            """),
        ExampleSheet(id: "kepler", title: "Tercera ley de Kepler", domain: .astronomy,
                     summary: "Periodo de la Tierra alrededor del Sol.", source: """
            # Tercera ley de Kepler: periodo de la Tierra
            a = 1 au
            T = 2 * pi * sqrt(a³ / GM_sun_N)

            T =
            # En días
            T → día =
            """),
        ExampleSheet(id: "escape-velocity", title: "Velocidad de escape", domain: .astronomy,
                     summary: "Velocidad para escapar de la atracción terrestre.", source: """
            # Velocidad de escape de la Tierra
            v_esc = sqrt(2 * GM_earth_N / R_earth_equatorial_N)

            v_esc → km/s =
            """),
        ExampleSheet(id: "geostationary", title: "Órbita geoestacionaria", domain: .astronomy,
                     summary: "Radio y altitud de una órbita de periodo 86 164,1 s.", source: """
            # Órbita geoestacionaria
            T = 86164,1 s
            r = (GM_earth_N * T² / (4 * pi²))^(1/3)
            altitud = r - R_earth_equatorial_N

            r =
            altitud → km =
            """),
        ExampleSheet(id: "dimensions", title: "Comprobar dimensiones", domain: .method,
                     summary: "Una igualdad homogénea y luego una suma imposible.", source: """
            # Los dos lados tienen la dimensión de una fuerza
            m * a == F
            F = 14,4 N
            a = 7,2 m/s²
            m = 2 kg

            # Esta suma es físicamente imposible; aparece un error incluso sin =
            2 m + 3 s
            """),
        ExampleSheet(id: "solve-unknown", title: "Hallar una incógnita", domain: .method,
                     summary: "¿Qué velocidad da 1000 J de energía cinética? Eval la busca.", source: """
            # ¿Qué velocidad da 1000 J de energía cinética?
            E = 1000 J
            m = 80 kg
            # «?» pide a Eval que halle v para que se cumpla la relación ==
            v = ? m/s
            E == 0,5 * m * v²

            # La otra solución (-5 m/s) se indica en la línea de v
            v → km/h =
            """)
    ]
}
