// Guess the city, one a line: city|clue. From all over the world.

const cityList = r'''
Paris|An iron tower built for an 1889 fair, and the Louvre
London|Big Ben's tower, red double-deckers and the Thames
Rome|The Colosseum, and a fountain you throw coins into
Venice|No cars in the old town, only boats on canals
Florence|A huge red dome, and Michelangelo's David
Milan|A marble cathedral bristling with spires, and fashion week
Naples|The home of pizza, beneath Vesuvius
Barcelona|Gaudi's unfinished basilica
Madrid|The Prado museum and Puerta del Sol
Seville|Flamenco, orange trees and a giant Gothic cathedral
Valencia|The birthplace of paella
Granada|The Alhambra palace on its hill
Lisbon|Yellow trams climbing seven hills
Porto|Sweet fortified wine cellars along the Douro
Amsterdam|Ringed canals and more bicycles than people
Brussels|A little statue of a boy, and the European Union
Bruges|A medieval canal town famous for lace and chocolate
Berlin|The Brandenburg Gate and the remains of a famous wall
Munich|The world's best-known beer festival
Hamburg|A huge port and the Elbphilharmonie concert hall
Cologne|Twin cathedral spires beside the Rhine
Vienna|Waltzes, coffee houses and the Schonbrunn Palace
Salzburg|Mozart's birthplace
Prague|An astronomical clock and Charles Bridge
Budapest|Thermal baths on both banks of the Danube
Warsaw|An old town rebuilt brick by brick after war
Krakow|A great market square and a dragon legend
Copenhagen|A small mermaid statue and Tivoli gardens
Stockholm|Built across fourteen islands, home of the Nobel banquet
Oslo|A sloping white opera house you can walk on
Bergen|Coloured wooden wharf houses and a gateway to fjords
Helsinki|A white cathedral and saunas by the Baltic
Reykjavik|The northernmost capital, warmed by hot springs
Dublin|A black stout brewery and the Book of Kells
Edinburgh|A castle on a volcanic rock and a summer festival
Manchester|Two famous football clubs and early cotton mills
Liverpool|The home of the Beatles
Athens|The Parthenon on the Acropolis
Santorini|Whitewashed houses with blue domes on a volcanic rim
Istanbul|A city on two continents, with Hagia Sophia
Ankara|A capital with Ataturk's mausoleum
Moscow|Red Square and onion-domed Saint Basil's
Saint Petersburg|The Hermitage and summer white nights
Kyiv|Golden-domed monasteries above the Dnipro
Zurich|A lakeside banking city with a huge clock face
Geneva|A giant water jet and the Red Cross headquarters
Monaco|A tiny state with a casino and a street Grand Prix
Nice|A long seafront promenade on the French Riviera
Lyon|A French food capital where two rivers meet
Dubrovnik|Walled old town on the Adriatic with marble streets
Belgrade|A fortress where the Sava meets the Danube
Sofia|A gold-domed Alexander Nevsky cathedral below Vitosha
Bucharest|One of the world's largest parliament buildings
Vilnius|A baroque old town and a republic of artists called Uzupis
Riga|Art nouveau streets and a huge central market in old hangars
Tallinn|A fairytale medieval old town on the Gulf of Finland
Valletta|A honey-coloured fortress capital on a Mediterranean island
New York|A statue with a torch, and Central Park
Los Angeles|A famous hillside sign and film studios
San Francisco|A red-orange bridge, fog and steep cable cars
Las Vegas|Casinos lighting up the desert
Chicago|Deep-dish pizza and a mirrored bean sculpture
Washington|A white domed Capitol and a tall obelisk
Boston|A famous tea party and Harvard next door
Seattle|A flying-saucer tower, rain and coffee
Miami|Art deco beach hotels and Latin music
New Orleans|Jazz, Mardi Gras and beignets
Nashville|The capital of country music
Orlando|Theme parks, led by a fairytale castle
Honolulu|Waikiki beach and a volcanic crater called Diamond Head
Toronto|A needle-like tower by Lake Ontario
Vancouver|Mountains meeting the Pacific, and Stanley Park
Montreal|A French-speaking city with a mountain in its name
Quebec City|Walled old streets and a grand chateau hotel
Ottawa|A canal that becomes a giant skating rink
Mexico City|Built on the old Aztec capital
Cancun|Caribbean beaches near Maya ruins
Havana|Classic American cars and a long sea wall
San Juan|Blue cobblestones and Spanish forts in Puerto Rico
Kingston|Reggae's home, where Bob Marley recorded
Panama City|Skyscrapers beside a famous canal
Bogota|A high Andean capital with a gold museum
Medellin|The city of eternal spring, with cable cars to the hills
Cartagena|A colourful walled Caribbean port in Colombia
Caracas|A capital under the Avila mountain
Quito|A colonial old town almost on the equator
Lima|A foggy clifftop capital famous for ceviche
Cusco|The old Inca capital, gateway to Machu Picchu
La Paz|A dizzyingly high city linked by cable cars
Santiago|A capital with the snowy Andes as its backdrop
Valparaiso|Hillside funiculars and street art by the Pacific
Buenos Aires|Tango, and a tall obelisk on a very wide avenue
Montevideo|A long riverside promenade and Uruguay's capital
Rio de Janeiro|A huge statue with open arms over the bay
Sao Paulo|South America's biggest city, a concrete forest
Brasilia|A planned capital shaped like an aeroplane
Salvador|Drums and pastel houses in Brazil's first capital
Cairo|Pyramids on the edge of a huge city on the Nile
Alexandria|An ancient library city on the Mediterranean
Luxor|The Valley of the Kings is across the river
Marrakesh|Red walls and a square full of storytellers
Fez|The world's most famous maze-like medina and tanneries
Casablanca|A vast seaside mosque, and a classic film's title
Tunis|A white-and-blue village and Carthage nearby
Algiers|The white city with a steep old casbah
Dakar|Africa's westernmost capital
Accra|Ghana's capital, with bright fishing boats
Lagos|Nigeria's giant coastal city of islands and bridges
Addis Ababa|Home of the African Union, high in the highlands
Nairobi|Giraffes roam a national park beside the city
Zanzibar City|Stone Town's carved doors and spice markets
Kigali|A spotless capital among a thousand hills
Cape Town|A flat-topped mountain above the sea
Johannesburg|A city built on gold mines, beside Soweto
Durban|A warm Indian Ocean port famous for bunny chow
Windhoek|The capital of Namibia, near two deserts
Antananarivo|A hilltop capital on the island of lemurs
Jerusalem|A golden dome and an ancient western wall
Tel Aviv|Bauhaus white buildings and Mediterranean beaches
Amman|A Roman theatre in Jordan's hilly capital
Beirut|Seaside corniche and the Pigeon Rocks
Damascus|One of the oldest lived-in cities, famous for steel
Baghdad|A round city of old on the Tigris
Tehran|A capital beneath the Alborz mountains and Milad Tower
Isfahan|Blue-tiled mosques around a vast royal square
Riyadh|The Saudi capital, with a tower shaped like a bottle opener
Mecca|The destination of the Hajj pilgrimage
Dubai|The world's tallest building
Abu Dhabi|A gleaming white grand mosque and a Louvre
Doha|A museum of Islamic art on the water, host of a World Cup final
Muscat|Low white buildings between mountains and sea in Oman
Kuwait City|Three blue-spotted water towers
Tashkent|Grand metro stations in Uzbekistan's capital
Samarkand|The tiled Registan on the Silk Road
Astana|A futuristic steppe capital with a tower holding a golden egg
Kabul|A high mountain valley capital with the Gardens of Babur
Karachi|Pakistan's huge port city by the Arabian Sea
Lahore|A great red mosque and a walled city of food streets
Islamabad|A planned capital with a tent-shaped mosque
Delhi|A Mughal red fort and a great arch for soldiers
Mumbai|A seaside gateway arch and the Hindi film industry
Kolkata|Yellow taxis, trams and a huge steel cantilever bridge
Chennai|A very long beach and classical dance season
Bengaluru|The garden city that became a tech hub
Hyderabad|A four-towered monument and famous biryani
Jaipur|The Pink City, with a palace of many windows
Agra|A white marble tomb by the river draws millions
Varanasi|Stone steps down to the Ganges, lit by evening lamps
Kathmandu|Temple squares and the gateway to Everest treks
Thimphu|A capital famous for having no traffic lights
Colombo|A lotus-shaped tower on Sri Lanka's coast
Dhaka|Cycle rickshaws in one of the most crowded capitals
Male|A tiny capital covering one whole coral island
Yangon|A giant golden pagoda
Bangkok|A grand palace, tuk-tuks and floating markets
Chiang Mai|Old moat, temples and night markets in northern Thailand
Vientiane|A golden stupa in the capital of Laos
Phnom Penh|A royal palace where the Mekong meets the Tonle Sap
Siem Reap|The town beside Angkor Wat
Hanoi|An old quarter around a lake with a turtle legend
Ho Chi Minh City|Once called Saigon, swarming with scooters
Kuala Lumpur|Twin towers joined by a sky bridge
Singapore|A lion with a fish tail spouting water
Jakarta|A sinking capital with a tall national monument
Ubud|Rice terraces and monkeys in the hills of Bali
Manila|A walled Spanish quarter on a huge bay
Hong Kong|Harbour skyline seen from The Peak
Macau|Portuguese tiles and giant casinos
Beijing|The Forbidden City
Shanghai|A riverfront of old banks facing futuristic towers
Xi'an|An army of clay soldiers nearby
Chengdu|Giant pandas and fiery hotpot
Lhasa|A great white and red palace on the roof of the world
Taipei|A bamboo-shaped skyscraper and night markets
Seoul|Royal palaces, K-pop and the Han river
Busan|Beaches, colourful hillside villages and a fish market
Tokyo|The world's busiest scramble crossing
Kyoto|Thousands of red gates and old geisha streets
Osaka|Neon signs, a castle and octopus balls
Hiroshima|A peace park and a preserved dome
Sapporo|A winter festival of giant snow sculptures
Ulaanbaatar|A very cold capital ringed by felt tents
Sydney|A sail-shaped opera house on the harbour
Melbourne|Laneway coffee, trams and a tennis Grand Slam
Brisbane|A river city with its own man-made beach
Perth|One of the most isolated big cities, on the Swan river
Auckland|The city of sails, built over old volcanoes
Wellington|A very windy capital with a cable car
Queenstown|Bungee jumping beside a mountain lake
Suva|The capital of Fiji
Verona|Romeo and Juliet's balcony and a Roman arena
Pisa|A bell tower that leans
Turin|The home of a famous shroud and Italian carmaking
Bologna|Endless covered walkways and the oldest university
Avignon|A half bridge and a palace of the popes
Bordeaux|World-famous wine vineyards all around
Strasbourg|Half-timbered houses and the European Parliament
Antwerp|The diamond capital of Belgium
Rotterdam|Cube houses and Europe's biggest port
Bilbao|A shimmering titanium Guggenheim museum
Oxford|Dreaming spires and a very old English university
Bath|Ancient Roman baths and honey-stone crescents
Glasgow|Scotland's biggest city, known for Mackintosh design
Belfast|The shipyard where Titanic was built
Calgary|A huge rodeo called the Stampede
Philadelphia|A cracked Liberty Bell
Austin|Live music and a festival called South by Southwest
Denver|The Mile High City
Guadalajara|The home region of mariachi and tequila
Nara|Friendly deer roaming temple grounds
''';
