import Foundation

// The span picker's chart: 139 bands from 100 kHz to 7.5 GHz that hobbyists, RFID and IoT engineers and students look
// for, each with what it's for, where (the Americas, Europe, worldwide, an entry for each where the rules differ) and
// what uses it. Edges from the FCC's tables (eCFR, 47 CFR), ITU footnotes, ERC Recommendation 70-03, EU decisions,
// 3GPP's band plans and the IEEE 802.11 channel plans, gathered and checked on 2026-11-28. A few are drawn as windows
// rather than regulatory edges: 315 MHz remotes, 978 and 1090 MHz (±1–3 MHz), the GNSS signals' reference bandwidths,
// and 5.8 GHz FPV video's channel centres. Overlapping bands (Wi-Fi, Bluetooth and the 2.4 GHz ISM band) are meant to
// stack in the chart's lanes.
extension ChartBand {
  /// The bands on the span picker's chart, by frequency.
  public static let all: [ChartBand] = [
    ChartBand(
      "Qi wireless charging", 100_000, 300_000, .other, region: "Worldwide",
      uses: "Inductive wireless chargers for phones and wearables (Qi) work in this range."),
    ChartBand(
      "LF RFID 125/134 kHz", 119_000, 135_000, .ism, region: "Worldwide",
      uses: "Low-frequency RFID: access cards and key fobs (125 kHz), car immobilisers and animal microchips (134.2 kHz)."),
    ChartBand(
      "2200 m amateur", 135_700, 137_800, .amateur, region: "Worldwide",
      uses: "The lowest amateur band, for weak-signal CW and digital modes."),
    ChartBand(
      "Longwave broadcast (LW)", 148_500, 283_500, .broadcast, region: "Europe",
      uses: "AM radio on long wave in Europe, North Africa and parts of Asia, on 9 kHz channels from 153 to 279 kHz."),
    ChartBand(
      "NDB aviation beacons", 190_000, 535_000, .aviation, region: "Worldwide",
      uses: "Non-directional beacons that aircraft ADF receivers home on (ICAO allows NDBs up to 1750 kHz)."),
    ChartBand(
      "630 m amateur", 472_000, 479_000, .amateur, region: "Worldwide",
      uses: "Medium-frequency amateur band for weak-signal CW and digital modes."),
    ChartBand(
      "AM broadcast (MW)", 526_500, 1_606_500, .broadcast, region: "Europe",
      uses: "AM radio in Europe, Africa and Asia on 9 kHz channels with carriers from 531 to 1602 kHz."),
    ChartBand(
      "AM broadcast (MW)", 535_000, 1_705_000, .broadcast, region: "Americas",
      uses: "AM radio stations on 10 kHz channels with carriers from 540 to 1700 kHz."),
    ChartBand(
      "160 m amateur", 1_800_000, 2_000_000, .amateur, region: "Americas",
      uses: "The 'top band' for night-time CW, SSB and FT8 contacts."),
    ChartBand(
      "160 m amateur", 1_810_000, 2_000_000, .amateur, region: "Europe",
      uses: "The 'top band'; ITU's primary allocation is 1810-1850 kHz and most European countries add 1850-2000 kHz."),
    ChartBand(
      "80 m amateur", 3_500_000, 3_800_000, .amateur, region: "Europe",
      uses: "80 m amateur band for CW, digital and SSB, busy at night."),
    ChartBand(
      "80 m amateur", 3_500_000, 4_000_000, .amateur, region: "Americas",
      uses: "80 m CW/digital and the 75 m voice segment, busy at night."),
    ChartBand(
      "60 m amateur", 5_351_500, 5_366_500, .amateur, region: "Worldwide",
      uses: "Narrow WRC-15 amateur band for CW, SSB and digital modes."),
    ChartBand(
      "Shortwave broadcast 49 m", 5_900_000, 6_200_000, .broadcast, region: "Worldwide",
      uses: "International shortwave broadcasting; a reliable night-time band all year."),
    ChartBand(
      "6.78 MHz ISM (wireless charging)", 6_765_000, 6_795_000, .ism, region: "Worldwide",
      uses: "ISM band used by magnetic-resonance wireless chargers (AirFuel) and industrial equipment."),
    ChartBand(
      "40 m amateur", 7_000_000, 7_200_000, .amateur, region: "Europe",
      uses: "The most used HF amateur band, open day and night."),
    ChartBand(
      "40 m amateur", 7_000_000, 7_300_000, .amateur, region: "Americas",
      uses: "The most used HF amateur band, open day and night."),
    ChartBand(
      "Shortwave broadcast 41 m", 7_200_000, 7_450_000, .broadcast, region: "Europe",
      uses: "International shortwave broadcasting in ITU Regions 1 and 3 (7.2-7.45 MHz since WRC-03)."),
    ChartBand(
      "Shortwave broadcast 41 m", 7_300_000, 7_400_000, .broadcast, region: "Americas",
      uses: "Shortwave broadcasting in the Americas, where 7.2-7.3 MHz belongs to the 40 m amateur band instead."),
    ChartBand(
      "EAS shop security tags (8.2 MHz)", 7_400_000, 8_800_000, .ism, region: "Worldwide",
      uses: "RF anti-theft labels and shop exit gates, which sweep around 8.2 MHz."),
    ChartBand(
      "Shortwave broadcast 31 m", 9_400_000, 9_900_000, .broadcast, region: "Worldwide",
      uses: "The busiest international shortwave broadcast band, good at night all year."),
    ChartBand(
      "Time signals 10 MHz (WWV)", 9_995_000, 10_005_000, .science, region: "Worldwide",
      uses: "Standard time and frequency stations such as WWV and WWVH; WWV also transmits on 2.5, 5, 15, 20 and 25 MHz."),
    ChartBand(
      "30 m amateur", 10_100_000, 10_150_000, .amateur, region: "Worldwide",
      uses: "Narrow amateur band for CW and digital modes only."),
    ChartBand(
      "13.56 MHz ISM (NFC, HF RFID)", 13_553_000, 13_567_000, .ism, region: "Worldwide",
      uses: "NFC phones, contactless payment and transit cards, and HF RFID tags."),
    ChartBand(
      "20 m amateur", 14_000_000, 14_350_000, .amateur, region: "Worldwide",
      uses: "The main worldwide long-distance (DX) amateur band."),
    ChartBand(
      "Shortwave broadcast 19 m", 15_100_000, 15_800_000, .broadcast, region: "Worldwide",
      uses: "Daytime international shortwave broadcasting, best in summer."),
    ChartBand(
      "17 m amateur", 18_068_000, 18_168_000, .amateur, region: "Worldwide",
      uses: "Small HF amateur band, good for daytime DX."),
    ChartBand(
      "15 m amateur", 21_000_000, 21_450_000, .amateur, region: "Worldwide",
      uses: "Daytime HF amateur band that opens worldwide near solar maximum."),
    ChartBand(
      "12 m amateur", 24_890_000, 24_990_000, .amateur, region: "Worldwide",
      uses: "Small HF amateur band, best near solar maximum."),
    ChartBand(
      "CB radio 27 MHz", 26_960_000, 27_410_000, .landMobile, region: "Worldwide",
      uses: "Citizens Band radio: 40 channels from 26.965 to 27.405 MHz, harmonised between the FCC and CEPT; the 27.12 MHz ISM band (RC toys) overlaps it."),
    ChartBand(
      "10 m amateur", 28_000_000, 29_700_000, .amateur, region: "Worldwide",
      uses: "Wide HF amateur band with SSB, CW, beacons and FM repeaters above 29.5 MHz."),
    ChartBand(
      "6 m amateur", 50_000_000, 52_000_000, .amateur, region: "Europe",
      uses: "The 'magic band' in Europe (ITU Region 1 allocation from WRC-19)."),
    ChartBand(
      "6 m amateur", 50_000_000, 54_000_000, .amateur, region: "Americas",
      uses: "The 'magic band', known for sudden sporadic-E openings."),
    ChartBand(
      "TV channels 2–6 (VHF low)", 54_000_000, 88_000_000, .broadcast, region: "Americas",
      uses: "Digital TV (ATSC) channels 2-6; the 72-76 MHz gap in the middle is not TV."),
    ChartBand(
      "ILS marker beacons", 74_800_000, 75_200_000, .aviation, region: "Worldwide",
      uses: "Outer, middle and inner marker beacons of instrument landing systems, all on 75 MHz."),
    ChartBand(
      "FM broadcast", 87_500_000, 108_000_000, .broadcast, region: "Europe",
      uses: "FM radio (VHF Band II) in Europe, Africa, Asia and Australia."),
    ChartBand(
      "FM broadcast", 88_000_000, 108_000_000, .broadcast, region: "Americas",
      uses: "FM radio stations on 200 kHz channels from 88.1 to 107.9 MHz."),
    ChartBand(
      "VOR / ILS localizer", 108_000_000, 117_975_000, .aviation, region: "Worldwide",
      uses: "VOR navigation beacons (108.00-117.95 MHz) and ILS localizers (108-112 MHz)."),
    ChartBand(
      "Airband (VHF AM voice)", 117_975_000, 137_000_000, .aviation, region: "Worldwide",
      uses: "Air-traffic control and pilot voice in AM from 118 to 136.975 MHz; 121.5 MHz is the emergency channel."),
    ChartBand(
      "137 MHz weather satellites", 137_000_000, 138_000_000, .science, region: "Worldwide",
      uses: "Meteor-M LRPT image downlinks (137.1/137.9 MHz) and ORBCOMM; the NOAA APT satellites were retired in 2025."),
    ChartBand(
      "2 m amateur", 144_000_000, 146_000_000, .amateur, region: "Europe",
      uses: "VHF FM repeaters, SSB/CW and satellites, including the ISS, in the 145.8-146.0 MHz satellite subband."),
    ChartBand(
      "2 m amateur", 144_000_000, 148_000_000, .amateur, region: "Americas",
      uses: "VHF FM repeaters, SSB/CW and satellites, including the ISS, in the 145.8-146.0 MHz satellite subband."),
    ChartBand(
      "VHF land mobile (US)", 150_000_000, 174_000_000, .landMobile, region: "Americas",
      uses: "Police, fire, EMS, utilities and business two-way radio on VHF."),
    ChartBand(
      "MURS (channels 1–3)", 151_814_375, 151_945_625, .landMobile, region: "Americas",
      uses: "Licence-free US Multi-Use Radio Service walkie-talkies, channels 1-3."),
    ChartBand(
      "MURS (channels 4–5)", 154_560_000, 154_610_000, .landMobile, region: "Americas",
      uses: "Licence-free US Multi-Use Radio Service walkie-talkies, channels 4-5."),
    ChartBand(
      "Marine VHF", 156_000_000, 162_025_000, .marine, region: "Worldwide",
      uses: "Ship-to-ship and ship-to-shore FM radio; channel 16 (156.8 MHz) is the distress and calling channel."),
    ChartBand(
      "AIS ship tracking", 161_962_500, 162_037_500, .marine, region: "Worldwide",
      uses: "Automatic Identification System position reports from ships on 161.975 and 162.025 MHz."),
    ChartBand(
      "NOAA Weather Radio", 162_387_500, 162_562_500, .science, region: "Americas",
      uses: "Continuous National Weather Service broadcasts and alerts on seven channels, 162.400-162.550 MHz."),
    ChartBand(
      "169 MHz smart metering", 169_400_000, 169_812_500, .ism, region: "Europe",
      uses: "Wireless M-Bus smart meters, asset tracking and social alarms."),
    ChartBand(
      "TV channels 7–13 (VHF high)", 174_000_000, 216_000_000, .broadcast, region: "Americas",
      uses: "Digital TV (ATSC) channels 7-13."),
    ChartBand(
      "DAB+ digital radio (Band III)", 174_000_000, 240_000_000, .broadcast, region: "Europe",
      uses: "DAB/DAB+ digital radio multiplexes (channels 5A-13F) and some DVB-T television in VHF Band III."),
    ChartBand(
      "1.25 m amateur", 222_000_000, 225_000_000, .amateur, region: "Americas",
      uses: "The 220 MHz amateur band (North America only), mostly FM repeaters."),
    ChartBand(
      "Military airband (UHF AM)", 225_000_000, 400_000_000, .aviation, region: "Worldwide",
      uses: "Military aircraft voice from 225.0 to 399.95 MHz, with 243.0 MHz as the guard channel."),
    ChartBand(
      "315 MHz remotes (key fobs, TPMS)", 314_000_000, 316_000_000, .ism, region: "Americas",
      uses: "Car key fobs, tyre-pressure sensors and garage remotes in North America."),
    ChartBand(
      "ILS glide slope", 328_600_000, 335_400_000, .aviation, region: "Worldwide",
      uses: "Glide-slope transmitters that give landing aircraft vertical guidance (paired with the localizer)."),
    ChartBand(
      "TETRA emergency services", 380_000_000, 400_000_000, .landMobile, region: "Europe",
      uses: "TETRA digital radio for police, fire and ambulance, usually 380-385 and 390-395 MHz."),
    ChartBand(
      "Radiosondes (weather balloons)", 400_150_000, 406_000_000, .science, region: "Worldwide",
      uses: "Weather-balloon radiosondes, often near 403 MHz (some use 1680 MHz instead)."),
    ChartBand(
      "406 MHz distress beacons", 406_000_000, 406_100_000, .landMobile, region: "Worldwide",
      uses: "COSPAS-SARSAT emergency beacons: EPIRBs on ships, ELTs on aircraft and personal locator beacons."),
    ChartBand(
      "70 cm amateur", 420_000_000, 450_000_000, .amateur, region: "Americas",
      uses: "UHF repeaters, digital voice, amateur TV and satellites (435-438 MHz)."),
    ChartBand(
      "70 cm amateur", 430_000_000, 440_000_000, .amateur, region: "Europe",
      uses: "UHF repeaters, digital voice and satellites (435-438 MHz); shares 433-435 MHz with ISM remotes."),
    ChartBand(
      "433 MHz ISM (remotes, sensors, LoRa)", 433_050_000, 434_790_000, .ism, region: "Europe",
      uses: "Key fobs, weather and alarm sensors, LoRa and LPD433 radios; 433.92 MHz Part 15 sensors are common in the Americas too."),
    ChartBand(
      "PMR446", 446_000_000, 446_200_000, .landMobile, region: "Europe",
      uses: "Licence-free walkie-talkies with 16 analogue and 32 digital (dPMR/DMR) channels."),
    ChartBand(
      "UHF land mobile (US)", 450_000_000, 470_000_000, .landMobile, region: "Americas",
      uses: "Business, industrial and public-safety two-way radio on UHF; FRS and GMRS sit inside it."),
    ChartBand(
      "FRS/GMRS 462 MHz", 462_537_500, 462_737_500, .landMobile, region: "Americas",
      uses: "FRS walkie-talkies and GMRS radios, FRS channels 1-7 and 15-22."),
    ChartBand(
      "FRS/GMRS 467 MHz", 467_537_500, 467_737_500, .landMobile, region: "Americas",
      uses: "FRS channels 8-14 and GMRS repeater inputs."),
    ChartBand(
      "TV channels 14–36 (UHF)", 470_000_000, 608_000_000, .broadcast, region: "Americas",
      uses: "Digital TV channels 14-36 after the 600 MHz repack; channel 37 just above (608-614 MHz) is kept for radio astronomy."),
    ChartBand(
      "TV broadcast UHF (Europe)", 470_000_000, 694_000_000, .broadcast, region: "Europe",
      uses: "DVB-T/DVB-T2 television (channels 21-48), kept for broadcasting until at least 2030; wireless mics share it."),
    ChartBand(
      "Cellular 600 MHz (Band 71/n71)", 617_000_000, 698_000_000, .cellular, region: "Americas",
      uses: "T-Mobile and Canadian 600 MHz LTE/5G: towers transmit at 617-652 MHz, phones at 663-698 MHz."),
    ChartBand(
      "Cellular 700 MHz uplink (Band 12)", 699_000_000, 716_000_000, .cellular, region: "Americas",
      uses: "Phones transmitting on lower-700 MHz LTE (AT&T, T-Mobile, US Cellular)."),
    ChartBand(
      "Cellular 700 MHz (Band 28)", 703_000_000, 788_000_000, .cellular, region: "Europe",
      uses: "LTE/5G: phones transmit at 703-733 MHz and towers at 758-788 MHz; Band 28 is also used in Asia-Pacific and Latin America."),
    ChartBand(
      "Cellular 700 MHz downlink (Bands 12/13/14/29)", 717_000_000, 768_000_000, .cellular, region: "Americas",
      uses: "LTE towers: Band 29 717-728, Band 12 729-746, Verizon Band 13 746-756 and FirstNet Band 14 758-768 MHz."),
    ChartBand(
      "700 MHz public safety (narrowband)", 769_000_000, 775_000_000, .landMobile, region: "Americas",
      uses: "Narrowband public-safety radio base stations; their mobiles transmit at 799-805 MHz."),
    ChartBand(
      "Cellular 700 MHz uplink (Bands 13/14)", 777_000_000, 798_000_000, .cellular, region: "Americas",
      uses: "Phones on Verizon Band 13 (777-787 MHz) and FirstNet Band 14 (788-798 MHz)."),
    ChartBand(
      "Cellular 800 MHz (Band 20)", 791_000_000, 862_000_000, .cellular, region: "Europe",
      uses: "LTE 800: towers transmit at 791-821 MHz and phones at 832-862 MHz."),
    ChartBand(
      "Cellular 850 MHz uplink (Band 5)", 824_000_000, 849_000_000, .cellular, region: "Americas",
      uses: "Phones on the original 850 MHz cellular band (LTE/5G; Band 26 extends it down to 814 MHz)."),
    ChartBand(
      "800 MHz trunked radio (public safety, SMR)", 851_000_000, 869_000_000, .landMobile, region: "Americas",
      uses: "Public-safety and business trunked radio base stations; mobiles transmit at 806-824 MHz."),
    ChartBand(
      "868 MHz SRD (LoRa, Sigfox, Z-Wave)", 863_000_000, 870_000_000, .ism, region: "Europe",
      uses: "LoRaWAN, Sigfox, Z-Wave, alarms and smart-home sensors in Europe."),
    ChartBand(
      "UHF RFID 865–868 MHz", 865_000_000, 868_000_000, .ism, region: "Europe",
      uses: "UHF RFID readers on four 2 W channels (865.7, 866.3, 866.9 and 867.5 MHz)."),
    ChartBand(
      "Cellular 850 MHz downlink (Band 5)", 869_000_000, 894_000_000, .cellular, region: "Americas",
      uses: "Cell towers on the 850 MHz band (Band 26 extends it down to 859 MHz)."),
    ChartBand(
      "GSM/LTE 900 uplink (Band 8)", 880_000_000, 915_000_000, .cellular, region: "Europe",
      uses: "Phones on the 900 MHz GSM/LTE band, used in Europe, Asia, Africa and parts of Latin America."),
    ChartBand(
      "33 cm amateur", 902_000_000, 928_000_000, .amateur, region: "Americas",
      uses: "Amateur band shared with the 915 MHz ISM band (LoRa, RFID)."),
    ChartBand(
      "915 MHz ISM (LoRa, RFID)", 902_000_000, 928_000_000, .ism, region: "Americas",
      uses: "LoRaWAN US915, UHF RFID (RAIN), Z-Wave, smart meters and toll tags."),
    ChartBand(
      "UHF RFID 915–921 MHz", 915_000_000, 921_000_000, .ism, region: "Europe",
      uses: "Newer 4 W UHF RFID channels (916.3, 917.5 and 918.7 MHz) in countries that allow them."),
    ChartBand(
      "GSM/LTE 900 downlink (Band 8)", 925_000_000, 960_000_000, .cellular, region: "Europe",
      uses: "Cell towers on the 900 MHz GSM/LTE band."),
    ChartBand(
      "Pagers (US)", 929_000_000, 932_000_000, .landMobile, region: "Americas",
      uses: "One-way paging networks (929-930 MHz private, 931-932 MHz common carrier)."),
    ChartBand(
      "DME / TACAN", 960_000_000, 1_215_000_000, .aviation, region: "Worldwide",
      uses: "Aircraft distance-measuring equipment (interrogations 1025-1150 MHz, replies 962-1213 MHz); the band also holds 1030/1090 MHz transponders and 978 MHz UAT."),
    ChartBand(
      "UAT 978 MHz (ADS-B)", 977_000_000, 979_000_000, .aviation, region: "Americas",
      uses: "US general-aviation ADS-B on the 978 MHz Universal Access Transceiver, plus FIS-B weather and TIS-B traffic broadcasts."),
    ChartBand(
      "ADS-B / Mode S 1090 MHz", 1_087_000_000, 1_093_000_000, .aviation, region: "Worldwide",
      uses: "Aircraft transponder replies and ADS-B position broadcasts (flight trackers); ground radars interrogate them on 1030 MHz."),
    ChartBand(
      "GPS L5 / Galileo E5", 1_166_220_000, 1_217_370_000, .navigation, region: "Worldwide",
      uses: "Modern GNSS band: GPS L5 and Galileo E5a at 1176.45 MHz, Galileo E5b and BeiDou B2b at 1207.14 MHz."),
    ChartBand(
      "GPS L2", 1_217_370_000, 1_237_830_000, .navigation, region: "Worldwide",
      uses: "Second GPS frequency (1227.60 MHz) used by dual-band and survey receivers."),
    ChartBand(
      "23 cm amateur", 1_240_000_000, 1_300_000_000, .amateur, region: "Worldwide",
      uses: "Secondary amateur microwave band shared with radars and GNSS signals (GLONASS L2, Galileo E6)."),
    ChartBand(
      "Hydrogen line (radio astronomy)", 1_400_000_000, 1_427_000_000, .science, region: "Worldwide",
      uses: "Protected radio-astronomy band around the 1420.4 MHz hydrogen line, where all transmissions are prohibited."),
    ChartBand(
      "Inmarsat L-band downlink", 1_525_000_000, 1_559_000_000, .navigation, region: "Worldwide",
      uses: "Inmarsat, Thuraya and Ligado satellite-to-user downlinks (their uplinks are at 1626.5-1660.5 MHz)."),
    ChartBand(
      "BeiDou B1I", 1_559_052_000, 1_563_144_000, .navigation, region: "Worldwide",
      uses: "BeiDou's original civil signal at 1561.098 MHz."),
    ChartBand(
      "GPS L1 / Galileo E1", 1_563_144_000, 1_587_696_000, .navigation, region: "Worldwide",
      uses: "The main GNSS frequency, 1575.42 MHz, used by every GPS receiver; Galileo E1 and BeiDou B1C share it."),
    ChartBand(
      "GLONASS L1 (G1)", 1_597_551_000, 1_605_886_500, .navigation, region: "Worldwide",
      uses: "GLONASS FDMA civil signals on channels 1602 MHz + k x 0.5625 MHz (k = -7 to +6)."),
    ChartBand(
      "Iridium", 1_616_000_000, 1_626_500_000, .navigation, region: "Worldwide",
      uses: "Iridium satellite phones, messengers and IoT modems (uplink and downlink share this band)."),
    ChartBand(
      "L-band weather satellites", 1_670_000_000, 1_710_000_000, .science, region: "Worldwide",
      uses: "GOES HRIT/GRB and polar-orbiter HRPT/AHRPT downlinks (for example Meteor-M at 1705 MHz)."),
    ChartBand(
      "AWS uplink (Band 66, 1.7 GHz)", 1_710_000_000, 1_780_000_000, .cellular, region: "Americas",
      uses: "Phones on the AWS-1/AWS-3 band."),
    ChartBand(
      "Cellular 1800 MHz (Band 3)", 1_710_000_000, 1_880_000_000, .cellular, region: "Europe",
      uses: "LTE/GSM 1800: phones at 1710-1785 MHz and towers at 1805-1880 MHz."),
    ChartBand(
      "PCS 1900 uplink (Band 2/25)", 1_850_000_000, 1_915_000_000, .cellular, region: "Americas",
      uses: "Phones on the 1900 MHz PCS band (LTE/5G n2/n25)."),
    ChartBand(
      "DECT cordless phones", 1_880_000_000, 1_900_000_000, .ism, region: "Europe",
      uses: "DECT cordless phones and headsets on ten channels."),
    ChartBand(
      "DECT 6.0 cordless phones", 1_920_000_000, 1_930_000_000, .ism, region: "Americas",
      uses: "DECT 6.0 cordless phones in the unlicensed PCS band."),
    ChartBand(
      "Cellular 2100 MHz uplink (Band 1)", 1_920_000_000, 1_980_000_000, .cellular, region: "Europe",
      uses: "Phones on the 2100 MHz IMT band (3G/LTE/5G n1)."),
    ChartBand(
      "PCS 1900 downlink (Band 2/25)", 1_930_000_000, 1_995_000_000, .cellular, region: "Americas",
      uses: "Cell towers on the 1900 MHz PCS band."),
    ChartBand(
      "Cellular 2100 MHz downlink (Band 1)", 2_110_000_000, 2_170_000_000, .cellular, region: "Europe",
      uses: "Cell towers on the 2100 MHz IMT band."),
    ChartBand(
      "AWS downlink (Band 66, 2.1 GHz)", 2_110_000_000, 2_200_000_000, .cellular, region: "Americas",
      uses: "Cell towers on the AWS band (paired with the 1.7 GHz uplink)."),
    ChartBand(
      "13 cm amateur", 2_300_000_000, 2_450_000_000, .amateur, region: "Europe",
      uses: "Secondary amateur microwave band (satellites at 2400-2450 MHz); national rules vary."),
    ChartBand(
      "SiriusXM satellite radio", 2_320_000_000, 2_345_000_000, .broadcast, region: "Americas",
      uses: "SiriusXM satellite radio (SDARS) for cars and homes in the US."),
    ChartBand(
      "13 cm amateur", 2_390_000_000, 2_450_000_000, .amateur, region: "Americas",
      uses: "US amateur microwave band, overlapping 2.4 GHz Wi-Fi; 2300-2310 MHz is also amateur."),
    ChartBand(
      "2.4 GHz ISM (Zigbee, Thread, microwave ovens)", 2_400_000_000, 2_483_500_000, .ism, region: "Worldwide",
      uses: "Microwave ovens, Zigbee/Thread, drones and countless unlicensed devices; ITU's ISM band runs to 2500 MHz."),
    ChartBand(
      "Wi-Fi 2.4 GHz (ch 1–13)", 2_401_000_000, 2_483_000_000, .wifi, region: "Worldwide",
      uses: "802.11b/g/n/ax Wi-Fi; channels 1, 6 and 11 are the usual set, and North America uses 1-11."),
    ChartBand(
      "Bluetooth / BLE", 2_402_000_000, 2_480_000_000, .wifi, region: "Worldwide",
      uses: "Bluetooth Classic (79 x 1 MHz) and Bluetooth Low Energy (40 x 2 MHz) channels."),
    ChartBand(
      "Globalstar downlink", 2_483_500_000, 2_500_000_000, .navigation, region: "Worldwide",
      uses: "Globalstar satellite phone and messaging downlink, just above 2.4 GHz Wi-Fi."),
    ChartBand(
      "Cellular 2.5 GHz (Band 41/n41)", 2_496_000_000, 2_690_000_000, .cellular, region: "Americas",
      uses: "Time-division LTE/5G (T-Mobile and C Spire in the US)."),
    ChartBand(
      "Cellular 2600 MHz (Bands 7/38)", 2_500_000_000, 2_690_000_000, .cellular, region: "Europe",
      uses: "LTE 2600: Band 7 uplink 2500-2570, time-division Band 38 2570-2620 and Band 7 downlink 2620-2690 MHz."),
    ChartBand(
      "S-band radar (airport, weather)", 2_700_000_000, 2_900_000_000, .aviation, region: "Worldwide",
      uses: "Airport surveillance radars, shared with S-band weather radars such as NEXRAD (2.7-3.0 GHz)."),
    ChartBand(
      "Ship radar (S-band)", 2_900_000_000, 3_100_000_000, .marine, region: "Worldwide",
      uses: "Maritime navigation radars and radar beacons (racons) in the S-band."),
    ChartBand(
      "5G 3.5 GHz (n78)", 3_400_000_000, 3_800_000_000, .cellular, region: "Europe",
      uses: "The main European 5G band (n78 itself spans 3300-3800 MHz worldwide)."),
    ChartBand(
      "5G 3.45 GHz (n77)", 3_450_000_000, 3_550_000_000, .cellular, region: "Americas",
      uses: "US 3.45 GHz Service 5G (part of band n77)."),
    ChartBand(
      "CBRS 3.5 GHz (Band 48/n48)", 3_550_000_000, 3_700_000_000, .cellular, region: "Americas",
      uses: "Citizens Broadband Radio Service: shared private LTE/5G and fixed wireless in the US."),
    ChartBand(
      "5G C-band 3.7 GHz (n77)", 3_700_000_000, 3_980_000_000, .cellular, region: "Americas",
      uses: "US 3.7 GHz Service 5G (n77); 3980-4140 MHz is being added next."),
    ChartBand(
      "C-band satellite downlink", 3_700_000_000, 4_200_000_000, .navigation, region: "Worldwide",
      uses: "Satellite TV and data downlinks to dish antennas; in the US satellites now use only 4.0-4.2 GHz, moving to 4.16-4.2 GHz."),
    ChartBand(
      "Radar altimeter", 4_200_000_000, 4_400_000_000, .aviation, region: "Worldwide",
      uses: "Aircraft radio altimeters that measure height above the ground during approach and landing."),
    ChartBand(
      "Wi-Fi 5 GHz U-NII-1", 5_150_000_000, 5_250_000_000, .wifi, region: "Worldwide",
      uses: "Wi-Fi channels 36-48 (part of Europe's 5150-5350 MHz band)."),
    ChartBand(
      "Wi-Fi 5 GHz U-NII-2A", 5_250_000_000, 5_350_000_000, .wifi, region: "Worldwide",
      uses: "Wi-Fi channels 52-64, which must detect and avoid radars (DFS)."),
    ChartBand(
      "Wi-Fi 5 GHz U-NII-2C", 5_470_000_000, 5_725_000_000, .wifi, region: "Worldwide",
      uses: "Wi-Fi channels 100-144 with radar detection (DFS); Europe's 5470-5725 MHz band."),
    ChartBand(
      "C-band weather radar", 5_600_000_000, 5_650_000_000, .science, region: "Worldwide",
      uses: "Ground-based weather radars; 5 GHz Wi-Fi channels 120-128 overlap them and must detect and avoid them (DFS)."),
    ChartBand(
      "5.8 GHz FPV video", 5_645_000_000, 5_945_000_000, .ism, region: "Worldwide",
      uses: "Analogue and digital first-person-view video from drones (bands A, B, E, F and Raceband)."),
    ChartBand(
      "5 cm amateur", 5_650_000_000, 5_850_000_000, .amateur, region: "Europe",
      uses: "Amateur microwave band, also used for FPV video and satellite uplinks."),
    ChartBand(
      "5 cm amateur", 5_650_000_000, 5_925_000_000, .amateur, region: "Americas",
      uses: "Amateur microwave band, also home to amateur FPV video and satellites."),
    ChartBand(
      "Wi-Fi 5 GHz U-NII-3", 5_725_000_000, 5_850_000_000, .wifi, region: "Americas",
      uses: "Wi-Fi channels 149-165."),
    ChartBand(
      "5.8 GHz ISM", 5_725_000_000, 5_875_000_000, .ism, region: "Worldwide",
      uses: "Wi-Fi channels 149-165, FPV video, wireless bridges and road-toll DSRC."),
    ChartBand(
      "Wi-Fi 5 GHz U-NII-4", 5_850_000_000, 5_895_000_000, .wifi, region: "Americas",
      uses: "Wi-Fi channels 169-177, opened in 2020 (indoor first)."),
    ChartBand(
      "ITS 5.9 GHz vehicle safety", 5_875_000_000, 5_935_000_000, .other, region: "Europe",
      uses: "Road and urban-rail ITS safety messages (ITS-G5 / C-V2X)."),
    ChartBand(
      "C-V2X vehicle safety (5.9 GHz)", 5_895_000_000, 5_925_000_000, .other, region: "Americas",
      uses: "Cellular vehicle-to-everything (C-V2X) safety messages between cars and roadside units."),
    ChartBand(
      "Wi-Fi 6E/7 6 GHz (U-NII-5 to 8)", 5_925_000_000, 7_125_000_000, .wifi, region: "Americas",
      uses: "Wi-Fi 6E and Wi-Fi 7, shared with fixed microwave links and C-band satellite uplinks."),
    ChartBand(
      "Wi-Fi 6E 6 GHz (lower band)", 5_945_000_000, 6_425_000_000, .wifi, region: "Europe",
      uses: "Low-power indoor Wi-Fi 6E/7 in the lower 6 GHz band."),
    ChartBand(
      "UWB channel 5", 6_240_000_000, 6_739_200_000, .ism, region: "Worldwide",
      uses: "Ultra-wideband ranging in phones, item trackers and digital car keys (IEEE 802.15.4z channel 5, 499.2 MHz wide)."),
  ]
}
