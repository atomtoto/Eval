extension ExampleLibrary {
    static let englishSheets: [ExampleSheet] = [
        ExampleSheet(id: "free-fall", title: "Free Fall", domain: .mechanics,
                     summary: "Distance and speed after a 3 s fall, with g.", source: """
            # Free fall from rest, without air resistance
            d = 0.5 * g * t²
            v = g * t
            t = 3 s

            d =
            v =
            # → km/h chooses the display unit; the final = shows the value
            v → km/h =
            """),
        ExampleSheet(id: "kinetic-energy", title: "Kinetic Energy", domain: .mechanics,
                     summary: "Energy of a moving mass.", source: """
            # Kinetic energy
            E = 0.5 * m * v²
            m = 80 kg
            v = 5 m/s

            E =
            # The speed of light is recognized
            c =
            """),
        ExampleSheet(id: "projectile", title: "Projectile Motion", domain: .mechanics,
                     summary: "Range, height and duration of an angled launch.", source: """
            # Projectile launched from the ground, without air resistance
            v0 = 20 m/s
            theta = 45 deg
            range = v0² * sin(2 * theta) / g
            h_max = (v0 * sin(theta))² / (2 * g)
            duration = 2 * v0 * sin(theta) / g

            range =
            h_max =
            duration =
            """),
        ExampleSheet(id: "pendulum", title: "Simple Pendulum", domain: .mechanics,
                     summary: "Period of small oscillations.", source: """
            # Simple pendulum, small oscillations
            T = 2 * pi * sqrt(l / g)
            l = 1 m

            T =
            """),
        ExampleSheet(id: "spring", title: "Mass on a Spring", domain: .mechanics,
                     summary: "Period and frequency of a mass on a spring.", source: """
            # Mass on a spring
            T = 2 * pi * sqrt(m / k)
            f = 1 / T
            m = 0.5 kg
            # k declared here replaces the Boltzmann constant
            k = 200 N/m

            T =
            f → Hz =
            """),
        ExampleSheet(id: "relativity", title: "Time Dilation", domain: .mechanics,
                     summary: "Lorentz factor at 80% of the speed of light.", source: """
            # Time dilation at 80% of c
            v = 0.8 * c
            gamma = 1 / sqrt(1 - v² / c²)

            gamma =
            v → km/s =
            """),
        ExampleSheet(id: "heater", title: "Electric Heater", domain: .electricity,
                     summary: "Current, power and energy used in 2 h.", source: """
            # Electric heater
            U = 230 V
            R = 52.9 Ω
            I = U / R
            P = U * I
            E = P * 2 h

            I =
            P =
            E → kWh =
            """),
        ExampleSheet(id: "rc-circuit", title: "RC Circuit", domain: .electricity,
                     summary: "Time constant and voltage of a charging capacitor.", source: """
            # Charging a capacitor (RC circuit)
            R = 10 kΩ
            C = 100 µF
            U0 = 12 V
            t = 1 s
            tau = R * C
            U_C = U0 * (1 - exp(-t / tau))

            tau =
            U_C =
            """),
        ExampleSheet(id: "coulomb", title: "Electrostatic Force", domain: .electricity,
                     summary: "Force between two point charges.", source: """
            # Electrostatic force between two charges
            q1 = 2 µC
            q2 = -3 µC
            r = 5 cm
            F = k_e * q1 * q2 / r²

            # A negative value means attraction
            F =
            """),
        ExampleSheet(id: "lens", title: "Converging Lens", domain: .optics,
                     summary: "Position and magnification of the image.", source: """
            # Image formed by a converging lens
            f = 50 mm
            d_o = 2 m
            d_i = 1 / (1 / f - 1 / d_o)
            gamma = -d_i / d_o

            d_i =
            gamma =
            """),
        ExampleSheet(id: "young", title: "Young’s Double Slit", domain: .optics,
                     summary: "Fringe spacing of an interference pattern.", source: """
            # Fringe spacing of Young’s double slit
            lambda = 650 nm
            D = 2 m
            a = 0.1 mm
            i = lambda * D / a

            i → mm =
            """),
        ExampleSheet(id: "ideal-gas", title: "Ideal Gas", domain: .thermodynamics,
                     summary: "Pressure of one mole of gas in 24 L.", source: """
            # Pressure of an ideal gas
            n = 1 mol
            T = 293.15 K
            V = 24 L
            p = n * R * T / V

            p → atm =
            """),
        ExampleSheet(id: "water-heating", title: "Heating Water", domain: .thermodynamics,
                     summary: "Energy and time to heat 1.5 kg of water by 80 K.", source: """
            # Heating water, without losses
            m = 1.5 kg
            c_water = 4180 J/kg/K
            ΔT = 80 K
            Q = m * c_water * ΔT
            P = 2 kW
            duration = Q / P

            Q → kJ =
            duration → min =
            """),
        ExampleSheet(id: "black-body", title: "The Sun as a Blackbody", domain: .thermodynamics,
                     summary: "Peak wavelength and radiant exitance of the Sun.", source: """
            # The Sun as a blackbody
            T = 5772 K
            lambda_max = b_Wien / T
            M = sigma_SB * T⁴

            lambda_max → nm =
            M → W/m² =
            """),
        ExampleSheet(id: "electron", title: "Accelerated Electron", domain: .quantum,
                     summary: "Speed and de Broglie wavelength at 100 V.", source: """
            # Electron accelerated through 100 V
            U = 100 V
            v = sqrt(2 * e * U / m_e)
            lambda = h / (m_e * v)

            v → km/s =
            lambda → pm =
            """),
        ExampleSheet(id: "photoelectric", title: "Photoelectric Effect", domain: .quantum,
                     summary: "Kinetic energy of the electrons ejected from sodium.", source: """
            # Photoelectric effect on sodium
            W = 2.28 eV
            lambda = 400 nm
            E_k = h * c / lambda - W

            E_k → eV =
            """),
        ExampleSheet(id: "hydrogen", title: "H-alpha Line", domain: .quantum,
                     summary: "Wavelength of the 3 → 2 transition of hydrogen.", source: """
            # H-alpha line of hydrogen (nucleus of infinite mass)
            E_3 = -E_h / (2 * 3²)
            E_2 = -E_h / (2 * 2²)
            lambda = h * c / (E_3 - E_2)

            lambda → nm =
            """),
        ExampleSheet(id: "light-energy", title: "Energy and Light", domain: .quantum,
                     summary: "Energy of a 550 nm photon.", source: """
            # Energy of a photon
            E = h * c / lambda
            lambda = 550 nm

            E → eV =
            # h and c are recognized constants
            c / lambda → THz =
            """),
        ExampleSheet(id: "kepler", title: "Kepler’s Third Law", domain: .astronomy,
                     summary: "Period of the Earth around the Sun.", source: """
            # Kepler’s third law: period of the Earth
            a = 1 au
            T = 2 * pi * sqrt(a³ / GM_sun_N)

            T =
            # In days
            T → day =
            """),
        ExampleSheet(id: "escape-velocity", title: "Escape Velocity", domain: .astronomy,
                     summary: "Speed needed to escape the Earth’s gravity.", source: """
            # Escape velocity from the Earth
            v_esc = sqrt(2 * GM_earth_N / R_earth_equatorial_N)

            v_esc → km/s =
            """),
        ExampleSheet(id: "geostationary", title: "Geostationary Orbit", domain: .astronomy,
                     summary: "Radius and altitude of an orbit with a period of 86,164.1 s.", source: """
            # Geostationary orbit
            T = 86164.1 s
            r = (GM_earth_N * T² / (4 * pi²))^(1/3)
            altitude = r - R_earth_equatorial_N

            r =
            altitude → km =
            """),
        ExampleSheet(id: "dimensions", title: "Checking Dimensions", domain: .method,
                     summary: "A homogeneous equality, then an impossible addition.", source: """
            # Both sides have the dimension of a force
            m * a == F
            F = 14.4 N
            a = 7.2 m/s²
            m = 2 kg

            # This addition is physically impossible; an error shows even without =
            2 m + 3 s
            """),
        ExampleSheet(id: "solve-unknown", title: "Finding an Unknown", domain: .method,
                     summary: "What speed gives 1000 J of kinetic energy? Eval finds it.", source: """
            # What speed gives 1000 J of kinetic energy?
            E = 1000 J
            m = 80 kg
            # “?” asks Eval to find the value of v that makes the == relation true
            v = ? m/s
            E == 0.5 * m * v²

            # The other solution (-5 m/s) is shown on the line of v
            v → km/h =
            """)
    ]
}
