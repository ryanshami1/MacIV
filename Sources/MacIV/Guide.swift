import SwiftUI

/// Who gives the missions of GTA IV, where, and what they are about. Names of the missions and all pictures come from the player's own game; the short descriptions are MacIV's own.
struct Contact: Identifiable {
    /// `face` is a picture in the police database, or one of the loading screens.
    struct Job { let script: String, number: Int, about: String; var place: Int? = nil }
    let id: String, name: String, about: String, face: String, icon: Int, jobs: [Job]
    /// The game's own numbered meeting points: x, y and the picture on the map.
    static let places: [Int: (x: Double, y: Double, icon: Int)] = [1: (816, -253, 27), 3: (921, -487, 23), 4: (921, 182, 74), 5: (1332, 115, 26), 6: (1329, -847, 28), 7: (896, -600, 69), 8: (959, -296, 28), 9: (989, -295, 27), 10: (413, 1474, 25), 11: (363, 1505, 35), 12: (-118, 1495, 34), 13: (778, 124, 32), 14: (860, -124, 32), 15: (-419, 1487, 44), 17: (-153, -899, 39), 18: (-120, -1036, 33), 19: (-407, 280, 39), 20: (-581, -276, 39), 21: (-65, 54, 92), 22: (-65, 54, 33), 23: (1396, 622, 42), 24: (-124, -257, 45), 25: (1362, 615, 40), 26: (-1144, -375, 40), 27: (1396, 622, 40), 28: (-1741, 246, 38), 29: (-794, 906, 38), 31: (-539, 821, 31), 32: (488, -499, 31), 33: (-1130, 415, 43), 34: (-1585, 27, 43), 35: (-1398, 1461, 37), 37: (-1398, 1451, 37), 38: (1195, 196, 36)]
    static let all: [Contact] = [
        .init(id: "roman", name: "roman bellic", about: "Niko's cousin. He runs a cab depot in Broker, gambles too much and always owes somebody money.", face: "loading 8_2", icon: 27, jobs: [
            .init(script: "roman1", number: 1, about: "Niko steps off the boat, and Roman's big American life turns out to be a small apartment. Drive the two of you there."),
            .init(script: "roman2", number: 2, about: "Drive Roman to the hardware store and a gambling den, and keep watch for the loan sharks he owes.", place: 1),
            .init(script: "roman3", number: 3, about: "Pick up Mallorie and Michelle, then get some new clothes to make an impression.", place: 1),
            .init(script: "roman4", number: 4, about: "The loan sharks have caught up with Roman. Get to him, fight them off and go after Dardan."),
            .init(script: "roman5", number: 5, about: "A first job for the cab firm: pick up Jermaine and take him where he wants to go.", place: 1),
            .init(script: "roman6", number: 6, about: "Drive Little Jacob to a meeting in Schottler and cover him from a lookout spot.", place: 1),
            .init(script: "roman7", number: 7, about: "Vlad has gone too far with Mallorie. Look for him at Comrades and don't let him get away.", place: 1),
            .init(script: "roman8p", number: 8, about: "Drive passengers for Roman's cab firm whenever you like."),
            .init(script: "roman9", number: 9, about: "Learn to use the computers at the tw@ internet cafe.", place: 1),
            .init(script: "roman11", number: 11, about: "The depot and the apartment are in danger. Get Roman and move to Bohan."),
            .init(script: "roman12", number: 12, about: "Roman has been kidnapped. Fight through the warehouse to the top floor and free him."),
            .init(script: "roman13", number: 13, about: "Roman has found one of the men Niko has been looking for."),
            .init(script: "roman14", number: 14, about: "The man Niko crossed an ocean to find is in the city. Decide what happens to him."),
            .init(script: "finale1a", number: 91, about: "The deal: go to the docks with Phil Bell for the money, and expect trouble."),
            .init(script: "finale1b", number: 92, about: "Revenge: get aboard the cargo ship and settle things with Dimitri."),
            .init(script: "finale1c", number: 93, about: "Roman and Mallorie are getting married. Go to the church."),
            .init(script: "roman10p", number: 10, about: "Find the cars and bikes on Brucie's list and bring them to his lockup.")]),
        .init(id: "vlad", name: "vlad glebov", about: "A small-time loan shark in Hove Beach who acts like a big one. Roman owes him money, so Niko works it off.", face: "vlad", icon: 23, jobs: [
            .init(script: "vlad1", number: 15, about: "Lean on a shop owner who hasn't paid. A brick through the window helps.", place: 3),
            .init(script: "vlad2", number: 16, about: "Collect from the owner of a laundromat, who would rather run for it.", place: 3),
            .init(script: "vlad3", number: 17, about: "Follow a debtor by train to his car, a silver Blista Compact, then clean it and lock it up.", place: 3),
            .init(script: "vlad4", number: 18, about: "Chase Ivan through a construction site and choose his fate.", place: 3)]),
        .init(id: "michelle", name: "michelle", about: "A friend of Mallorie and the first person Niko dates in the city.", face: "", icon: 74, jobs: [.init(script: "michelle1", number: 96, about: "A first date: go bowling at Firefly Island and drive carefully.", place: 4)]),
        .init(id: "jacob", name: "little jacob", about: "A Jamaican arms dealer who works with Real Badman. One of Niko's most loyal friends.", face: "little_jacob", icon: 26, jobs: [
            .init(script: "jacob1", number: 19, about: "Drive Jacob to deal with some dealers in the neighbourhood.", place: 5),
            .init(script: "jacob2", number: 20, about: "Follow a dealer on foot to his apartment without being noticed, then break in.", place: 5),
            .init(script: "jacob3p", number: 21, about: "Pick up packages for Jacob and deliver them before the buyers leave.")]),
        .init(id: "faustin", name: "mikhail faustin", about: "The violent and unpredictable boss of the Russian mob in Hove Beach, with Dimitri Rascalov at his side.", face: "faustin", icon: 28, jobs: [
            .init(script: "faustin1", number: 22, about: "Take a police car, pull over the right van and bring it to the lockup.", place: 9),
            .init(script: "faustin2", number: 23, about: "Go with Dimitri to frighten a shopkeeper who won't pay for protection.", place: 6),
            .init(script: "faustin3", number: 24, about: "Find Lenny Petrovic, a son of the rival boss, and kill him.", place: 8),
            .init(script: "faustin4", number: 25, about: "Go to Firefly Island and take out a group of bikers, one of whom is seeing Faustin's daughter.", place: 6),
            .init(script: "faustin5", number: 26, about: "Drive a truck full of explosives into a garage, carefully, and get out.", place: 6),
            .init(script: "faustin6", number: 27, about: "Dimitri wants Faustin gone. Go to the Perestroika club and finish it.", place: 7),
            .init(script: "faustin7", number: 28, about: "Collect the payment from Dimitri with Little Jacob as backup.")]),
        .init(id: "manny", name: "manny escuela", about: "A former gang member in South Bohan who says he is cleaning up the streets, preferably on camera.", face: "manny", icon: 25, jobs: [
            .init(script: "manny1", number: 29, about: "Follow a dealer to his warehouse and wipe out the gang inside.", place: 10),
            .init(script: "manny2", number: 30, about: "Clear a group of dealers off a corner and don't let the ones in the car escape.", place: 10),
            .init(script: "manny3", number: 31, about: "Follow the train, then take out the men who get off it.", place: 10)]),
        .init(id: "elizabeta", name: "elizabeta torres", about: "A drug dealer in Bohan with connections everywhere and nerves that are wearing thin.", face: "elizabeta", icon: 35, jobs: [
            .init(script: "elizabeta1", number: 32, about: "Watch over a deal from the rooftop with a sniper rifle.", place: 11),
            .init(script: "elizabeta2", number: 33, about: "Go to a deal with Playboy X that turns out to be a trap, and fight your way out.", place: 11),
            .init(script: "elizabeta3", number: 34, about: "Get Elizabeta's cocaine back from the old hospital, past the gang and the police.", place: 11),
            .init(script: "elizabeta4", number: 35, about: "Take two bodies in the trunk to a doctor, without drawing attention.", place: 11)]),
        .init(id: "dwayne", name: "dwayne forge", about: "Once a big name in North Holland, now out of prison into a world that has moved on without him.", face: "dwayne_forge", icon: 34, jobs: [
            .init(script: "dwayne1", number: 36, about: "Find Dwayne's ex-girlfriend Cherise and get back the money taken from him.", place: 12),
            .init(script: "dwayne3", number: 37, about: "Go into the Triangle Club, find the managers and take them out.", place: 12)]),
        .init(id: "brucie", name: "brucie kibbutz", about: "Runs a garage in Broker. Loud, full of bull shark testosterone and surprisingly fond of Niko.", face: "brucie", icon: 32, jobs: [
            .init(script: "brucie1", number: 38, about: "Use a police computer to find Lyle Rivas, then stop him.", place: 14),
            .init(script: "brucie2", number: 39, about: "Steal a car for Brucie and bring it back in one piece.", place: 13),
            .init(script: "brucie3a", number: 40, about: "Use love-meet.net to set up a date with French Tom.", place: 13),
            .init(script: "brucie3b", number: 41, about: "Meet French Tom at the diner and take him down."),
            .init(script: "brucie4", number: 42, about: "Pick up a race car, take Brucie along and win the race.", place: 14),
            .init(script: "brucie5p", number: 43, about: "Street races that Brucie sets up. Call him when you want one.")]),
        .init(id: "playboy", name: "playboy x", about: "A dealer in North Holland with a penthouse and big plans. He sees Dwayne as an old embarrassment.", face: "playboy_x", icon: 44, jobs: [
            .init(script: "playboy2", number: 44, about: "Photograph a group at the basketball courts so Playboy can pick out Marlon, then take him down.", place: 15),
            .init(script: "playboy3", number: 45, about: "Clear the union leaders from a construction site, starting with the lookouts.", place: 15),
            .init(script: "playboy4", number: 46, about: "Playboy and Dwayne each want the other one dead. Choose who lives.")]),
        .init(id: "francis", name: "francis mcreary", about: "The second oldest McReary brother and a senior police officer with a lot to hide.", face: "", icon: 39, jobs: [
            .init(script: "francis1", number: 47, about: "Find a blackmailer in a crowd by calling his phone and seeing who picks up.", place: 18),
            .init(script: "francis2a", number: 48, about: "Apply online for a job at a law firm.", place: 19),
            .init(script: "francis2b", number: 49, about: "Go to the job interview and kill the lawyer, Goldberg."),
            .init(script: "francis3", number: 50, about: "Hunt down a drug dealer in Holland and choose Clarence's fate.", place: 19),
            .init(script: "francis4", number: 51, about: "Lure a dealer to his window from a rooftop opposite and take the shot.", place: 17),
            .init(script: "francis5", number: 52, about: "Francis and Derrick each want the other gone. Choose which brother dies.", place: 20),
            .init(script: "francis6", number: 53, about: "Go to the funeral of the brother who died, and expect gunfire.")]),
        .init(id: "ulp", name: "united liberty paper", about: "An unnamed government man who uses the paper company as cover, and who can help Niko find the person he is looking for.", face: "", icon: 92, jobs: [
            .init(script: "cia1", number: 54, about: "Find Oleg Minkov and make sure he doesn't get away.", place: 22),
            .init(script: "cia2", number: 55, about: "Use a police computer to find Adam Dimayev and take out his crew.", place: 21),
            .init(script: "cia3", number: 56, about: "Steal a helicopter and use it to bring another one down.", place: 21),
            .init(script: "cia4", number: 57, about: "Fly while Little Jacob shoots a helicopter out of the sky.")]),
        .init(id: "packie", name: "packie mcreary", about: "The youngest McReary brother, a robber from Dukes who is always ready for another job.", face: "packie_mcreary", icon: 42, jobs: [
            .init(script: "packie1", number: 58, about: "Watch a Triad shipment from the roof, then steal it.", place: 23),
            .init(script: "packie2", number: 59, about: "Take a boat to a deal on Colony Island and hold off the mob.", place: 23),
            .init(script: "packie3", number: 60, about: "The bank job. Put on a suit, and get out alive with the money.")]),
        .init(id: "ray", name: "ray boccino", about: "A captain in the Pegorino family with a restaurant in Little Italy and a plan involving diamonds.", face: "ray_boccino", icon: 45, jobs: [
            .init(script: "ray1", number: 61, about: "Find Alonzo to learn where Teddy Benavidez lives, then go up and see him.", place: 24),
            .init(script: "ray2", number: 62, about: "Pick up diamonds hidden in the trash, driving a garbage truck.", place: 24),
            .init(script: "ray3", number: 63, about: "Luca and his friends kept the diamonds. Get them back.", place: 24),
            .init(script: "ray4", number: 64, about: "Sell the diamonds at the Libertonian museum and get out when it goes wrong.", place: 24),
            .init(script: "ray5", number: 65, about: "Chase two bikers of The Lost through the subway tunnels.", place: 24),
            .init(script: "ray6", number: 66, about: "Get to the penthouse of the Majestic Hotel and kill Isaac.", place: 24)]),
        .init(id: "gerry", name: "gerry mcreary", about: "The brother who runs the family's business, also from inside prison.", face: "gerry_mcreary", icon: 40, jobs: [
            .init(script: "gerry1", number: 67, about: "Put a bomb under the Ancelottis' car, follow it to the meeting and set it off.", place: 25),
            .init(script: "gerry2", number: 68, about: "Take a man's clothes and bike to get close to Frankie Garone.", place: 27),
            .init(script: "gerry3a", number: 69, about: "Answer Gracie Ancelotti's car advert online.", place: 26),
            .init(script: "gerry3b", number: 70, about: "Take Gracie for a test drive that ends in a kidnapping."),
            .init(script: "gerry4", number: 71, about: "Move Gracie to a new hiding place before her family finds her.", place: 26),
            .init(script: "gerry5", number: 72, about: "Swap Gracie for the diamonds, with Packie along.", place: 26)]),
        .init(id: "derrick", name: "derrick mcreary", about: "The oldest brother, back from Ireland with a drug habit and old friends who want him dead.", face: "", icon: 38, jobs: [
            .init(script: "derrick1", number: 73, about: "Use a police computer to find Bucky Sligo, then follow him to his crew.", place: 28),
            .init(script: "derrick2", number: 74, about: "Protect Kim's boat on its way in, with a rocket launcher.", place: 29),
            .init(script: "derrick3", number: 75, about: "Break Aiden O'Malley out of a prison convoy and take him to the cliffs.", place: 28)]),
        .init(id: "bernie", name: "bernie crane", about: "Someone Niko knew in the war under another name, now living openly in Middle Park and being threatened for it.", face: "loading 1_2", icon: 31, jobs: [
            .init(script: "bernie1", number: 76, about: "Go for a run with Bernie in the park and stop the man who has been bothering him.", place: 31),
            .init(script: "bernie2", number: 77, about: "Drive Bernie and Bryce away from the men who are after them.", place: 31),
            .init(script: "bernie3", number: 78, about: "Dimitri's men are blackmailing Bryce. Go with Bernie and chase them by boat.", place: 32)]),
        .init(id: "bell", name: "phil bell", about: "A calm businessman in Alderney with ties to the Pegorino family, who prefers others to take the risks.", face: "phil_bell", icon: 43, jobs: [
            .init(script: "bell2", number: 79, about: "Take a shipment from the Russians at a boatyard and escape by boat.", place: 34),
            .init(script: "bell3p", number: 80, about: "Contracts from pay phones: find each target and take them out."),
            .init(script: "bell5", number: 81, about: "Find Chubby Charlie in the old Sprunk factory.", place: 33),
            .init(script: "bell6", number: 82, about: "Jump onto a moving truck full of heroin and take it over.", place: 33),
            .init(script: "bell7", number: 83, about: "Bring the heroin to safety with the police close behind.", place: 33)]),
        .init(id: "jimmy", name: "jimmy pegorino", about: "Boss of a small Alderney family who badly wants a seat with the big ones.", face: "jimmy_pegorino", icon: 37, jobs: [
            .init(script: "jimmy1", number: 84, about: "Drive Pegorino to a meeting with the Pavanos and get him out alive."),
            .init(script: "jimmy2", number: 85, about: "Go after the Pavanos, who are on the move.", place: 37),
            .init(script: "jimmy3", number: 86, about: "Go into the hospital and finish off Anthony Corrado quietly.", place: 35),
            .init(script: "jimmy4", number: 87, about: "Pegorino thinks Ray is a traitor. Find him in East Holland.")]),
        .init(id: "gambetti", name: "jon gravelli", about: "The aging head of the Gambetti family, who runs things from a hospital bed.", face: "", icon: 36, jobs: [
            .init(script: "gambetti1", number: 88, about: "Drive Bobby Jefferson in a convoy and protect him from attackers.", place: 38),
            .init(script: "gambetti2", number: 89, about: "Go to a restaurant, question the manager and find Kim.", place: 38),
            .init(script: "gambetti3", number: 90, about: "Destroy the vans full of cocaine in a guarded compound.", place: 38)])]
    /// The first one that isn't passed yet, once somebody's story has begun.
    func next(_ passed: Set<String>) -> Job? { let main = jobs.filter { !$0.script.hasSuffix("p") }; return main.contains { passed.contains($0.script) } ? main.first { !passed.contains($0.script) } : nil }
    static let shops: [Int: String] = [21: "burger shot", 22: "cluckin' bell", 24: "internet cafe", 29: "safehouse", 46: "pool", 47: "bar", 48: "boat tour", 49: "bowling", 50: "clothes shop", 51: "club", 52: "darts", 56: "helicopter tour", 57: "restaurant", 59: "gun shop", 66: "strip club", 70: "comedy club", 71: "cabaret", 75: "pay 'n' spray", 79: "lawyer", 91: "car wash"]
    /// The pictures on the game's map, in its own order.
    static let icons = ["higher", "level", "lower", "objective_higher", "objective", "objective_lower", "centre", "north", "waypoint", "weapon_pistol", "weapon_shotgun", "weapon_smg", "weapon_assault_rifle", "weapon_rocket", "weapon_grenades", "weapon_molotov", "weapon_sniper", "weapon_bat", "weapon_knife", "weapon_health", "weapon_armour", "burgershot", "chicken", "vlad", "internet", "manny", "littlejacob", "roman", "faustin", "safehouse", "taxi", "berniecrane", "brucie", "cia", "dwayne", "elizabeta", "gambetti", "jimmy", "mcderrick", "mcfrancis", "mcgerry", "mckatie", "mcpackie", "philbell", "playboyx", "rayboccino", "8ball", "bar", "boattour", "bowling", "clothes", "club", "darts", "dwayne_red", "girlfriend", "playboyx_red", "helitour", "restaurant", "station", "weapons", "police", "fire", "hospital", "male", "female", "raceflag", "stripclub", "empty", "police_chase", "dimitri", "comedy", "cabaret", "ransom", "police_heli", "michelle", "sprayshop", "assassin", "snake", "deal", "car", "lawyer", "cup", "multiplayer", "station_3", "station_8", "station_a", "station_b", "station_c", "station_e", "station_j", "station_k", "carwash", "united_liberty_paper"]
}

/// Pictures and names for the map and its cards, from the player's own game.
struct GuideArt: @unchecked Sendable {
    var icons: [Int: CGImage] = [:], faces: [String: CGImage] = [:], titles: [Int: String] = [:]
    static func read(_ lib: GameLibrary) -> GuideArt {
        var a = GuideArt(); func pictures(_ f: String) -> [String: TextureData] { guard let d = try? Data(contentsOf: lib.root.appendingPathComponent(f)), let r = Resource(d) else { return [:] }; return Dictionary(Models.textures(r).values.map { ((($0.name as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased(), $0) }, uniquingKeysWith: { x, _ in x }) }
        let b = pictures("pc/textures/blips.wtd"); for (i, n) in Contact.icons.enumerated() { if let t = b["radar_" + n] { a.icons[i] = t.image(near: 64) } }
        let p = pictures("pc/textures/pdbstory.wtd"), l = pictures("pc/textures/loadingscreens.wtd")
        for c in Contact.all { if c.face.hasPrefix("loading ") { let k = String(c.face.dropFirst(8)); a.faces[c.id] = (l[k] ?? l.first { $0.key.hasSuffix(k) }?.value)?.image(near: 512) } else if let t = p[c.face] { a.faces[c.id] = t.image(near: 512) }; for j in c.jobs { a.titles[j.number] = lib.words("M_\(j.number)") } }
        return a
    }
}

/// Someone from the map: a picture, who they are, and their missions.
struct ContactCard: View {
    let contact: Contact, art: GuideArt, passed: Set<String>, close: () -> Void
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ZStack { Metro.faint; if let f = art.faces[contact.id] { Image(decorative: f, scale: 1).resizable().scaledToFit() } else if let i = art.icons[contact.icon] { Image(decorative: i, scale: 1).resizable().interpolation(.high).scaledToFit().padding(26) } else { Image(systemName: "person.fill").font(.system(size: 44)).foregroundStyle(Metro.dim) } }.frame(width: 120, height: 150).clipped()
                VStack(alignment: .leading, spacing: 6) { Text(contact.name).font(.system(size: 30, weight: .thin)).fixedSize(horizontal: false, vertical: true); Text(contact.about).font(.plain(14)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 0); Round(icon: "xmark", size: 36, help: "back to the map", action: close)
            }
            let next = contact.next(passed)
            ForEach(contact.jobs, id: \.script) { j in let done = passed.contains(j.script), now = j.script == next?.script; HStack(alignment: .top, spacing: 12) {
                Image(systemName: done ? "checkmark" : now ? "arrow.right" : "circle").font(.system(size: 14, weight: .semibold)).frame(width: 30, height: 30).background(done ? Metro.emerald : now ? Metro.magenta : Metro.faint)
                VStack(alignment: .leading, spacing: 2) { Text((art.titles[j.number] ?? j.script).lowercased()).font(.light(20)).fixedSize(horizontal: false, vertical: true); Text(j.about).font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true); if done || now { Text(done ? "passed" : j.place == nil ? "next, starts by phone or by itself" : "next").font(.plain(12)).foregroundStyle(done ? Metro.emerald : Metro.magenta) } }
            }.accessibilityElement(children: .combine) }
        }.padding(16).frame(maxWidth: 620, alignment: .leading) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Metro.panel).foregroundStyle(.white)
    }
}
