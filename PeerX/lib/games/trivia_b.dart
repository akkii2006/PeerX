// Trivia, one question a line: question|right answer|wrong|wrong|wrong.

const triviaTech = r'''
What does CPU stand for?|Central Processing Unit|Computer Power Unit|Central Program Utility|Core Processing Utility
What does GPU stand for?|Graphics Processing Unit|General Program Unit|Graphical Power Utility|Global Processing Unit
What does RAM stand for?|Random Access Memory|Read And Modify|Rapid Action Memory|Remote Access Module
What does ROM stand for?|Read Only Memory|Random Output Memory|Run On Memory|Remote Operating Module
What does SSD stand for?|Solid State Drive|System Storage Disk|Super Speed Device|Serial Stored Data
What does USB stand for?|Universal Serial Bus|United System Board|Universal Storage Block|User Service Bridge
What does URL stand for?|Uniform Resource Locator|Universal Reference Link|United Routing Line|User Request Language
What does HTML stand for?|HyperText Markup Language|High Tech Machine Language|Hyper Transfer Mail Link|Home Tool Markup Language
What does HTTP stand for?|HyperText Transfer Protocol|High Transfer Text Process|Home Text Transport Path|Hyper Terminal Tool Protocol
What does the S in HTTPS stand for?|Secure|Server|Simple|Standard
What does DNS stand for?|Domain Name System|Data Network Service|Digital Node Server|Direct Name Source
What does VPN stand for?|Virtual Private Network|Verified Public Node|Virtual Protocol Number|Visual Packet Network
What does LAN stand for?|Local Area Network|Large Access Node|Linked Array Net|Long Area Number
What does PDF stand for?|Portable Document Format|Printed Data File|Public Document Folder|Page Display Form
What does GPS stand for?|Global Positioning System|General Path Service|Ground Position Sensor|Global Phone Signal
What does QR stand for in QR code?|Quick Response|Quality Read|Quantum Record|Query Result
What does AI stand for?|Artificial Intelligence|Automated Interface|Applied Internet|Advanced Input
What does API stand for?|Application Programming Interface|Automated Program Input|Applied Process Index|Access Point Internet
What does SQL mostly work with?|Databases|Images|Audio|Networks
What number system do computers use at the lowest level?|Binary|Decimal|Octal|Roman
How many bits are in a byte?|8|4|16|2
How many bytes are in a kibibyte?|1024|1000|512|2048
Which is larger, a terabyte or a gigabyte?|Terabyte|Gigabyte|They are equal|Depends on the file
What is the binary for the number 5?|101|110|011|1001
Who co-founded Microsoft with Paul Allen?|Bill Gates|Steve Jobs|Larry Page|Elon Musk
Who co-founded Apple with Steve Wozniak?|Steve Jobs|Tim Cook|Bill Gates|Jeff Bezos
Who founded Amazon?|Jeff Bezos|Jack Ma|Mark Zuckerberg|Larry Ellison
Who co-founded Google with Sergey Brin?|Larry Page|Eric Schmidt|Sundar Pichai|Jerry Yang
Who co-founded Facebook?|Mark Zuckerberg|Jack Dorsey|Evan Spiegel|Kevin Systrom
Who is credited with inventing the World Wide Web?|Tim Berners-Lee|Vint Cerf|Alan Turing|Linus Torvalds
Who created the Linux kernel?|Linus Torvalds|Richard Stallman|Dennis Ritchie|Ken Thompson
Who created the Python programming language?|Guido van Rossum|James Gosling|Bjarne Stroustrup|Brendan Eich
Who created JavaScript?|Brendan Eich|James Gosling|Larry Wall|Anders Hejlsberg
Who created the Java programming language?|James Gosling|Dennis Ritchie|Guido van Rossum|Niklaus Wirth
Who created the C programming language?|Dennis Ritchie|Bjarne Stroustrup|Grace Hopper|John McCarthy
Who created C++?|Bjarne Stroustrup|Ken Thompson|James Gosling|Yukihiro Matsumoto
Who is often called the first computer programmer?|Ada Lovelace|Grace Hopper|Alan Turing|Charles Babbage
Who designed the Analytical Engine?|Charles Babbage|Blaise Pascal|John von Neumann|Herman Hollerith
Which British mathematician helped break the Enigma code?|Alan Turing|Isaac Newton|Bertrand Russell|Tim Berners-Lee
Which company makes the iPhone?|Apple|Samsung|Google|Nokia
Which company develops Android?|Google|Apple|Microsoft|Amazon
Which company makes the PlayStation?|Sony|Nintendo|Microsoft|Sega
Which company makes the Xbox?|Microsoft|Sony|Nintendo|Atari
Which company makes the Switch console?|Nintendo|Sony|Valve|Sega
Which company owns YouTube?|Google|Meta|Microsoft|Netflix
Which company owns Instagram and WhatsApp?|Meta|Google|Snap|ByteDance
Which company owns TikTok?|ByteDance|Tencent|Meta|Baidu
Which company owns GitHub?|Microsoft|Google|Amazon|Oracle
Which operating system has a penguin mascot?|Linux|Windows|macOS|Solaris
What is Apple's desktop operating system called?|macOS|Windows|ChromeOS|Ubuntu
Which of these is a web browser?|Firefox|Photoshop|Excel|Blender
Which of these is a programming language?|Rust|Figma|Docker Hub|Chrome
Which of these is a version control tool?|Git|Nginx|Redis|Figma
What is a spreadsheet program made by Microsoft?|Excel|Word|PowerPoint|Outlook
What does Wi-Fi let devices do?|Connect without cables|Charge without power|Print in colour|Store more files
Which short-range wireless standard is named after a Viking king?|Bluetooth|Zigbee|NFC|LoRa
What does NFC stand for?|Near Field Communication|New File Container|Network Fast Channel|Node Frequency Control
What technology do contactless card payments use?|NFC|Infrared|Sonar|Ethernet
What does end-to-end encryption mean?|Only the sender and receiver can read it|The server can read it|It is never stored anywhere|It cannot be copied
What is a public key used for in cryptography?|Encrypting or verifying|Charging a device|Compressing files|Naming a network
What is phishing?|Tricking people into giving secrets|Fixing software bugs|Speeding up a network|Deleting old files
What is malware?|Harmful software|Broken hardware|A slow network|An old browser
What is ransomware?|Malware that locks files for payment|A paid antivirus|A type of firewall|A backup service
What does a firewall do?|Filters network traffic|Cools the processor|Stores passwords|Backs up photos
What does two-factor authentication add?|A second proof of identity|A second screen|A longer username|A faster login
What is open source software?|Its code is free to read and change|It has no licence|It only runs online|It cannot be sold
What is the cloud?|Computers you use over the internet|A kind of Wi-Fi|A screen technology|A battery type
What is a server?|A computer that provides services to others|A keyboard driver|A type of cable|A screen size
What is a bug in software?|A mistake in the program|A hidden feature|A virus only|A type of update
Who popularised the term debugging with a real moth?|Grace Hopper|Ada Lovelace|Alan Kay|Margaret Hamilton
Whose team wrote the flight software for Apollo?|Margaret Hamilton|Katherine Johnson|Grace Hopper|Sally Ride
What was the first message network that led to the internet?|ARPANET|Ethernet|Usenet|Minitel
What does IP in IP address stand for?|Internet Protocol|Internal Port|Input Path|Instant Packet
Which version of IP uses 128-bit addresses?|IPv6|IPv4|IPv5|IPv2
What port does HTTPS usually use?|443|80|21|25
What does SMTP send?|Email|Video calls|Web pages|Printer jobs
What is a pixel?|The smallest dot of a picture|A type of camera|A unit of memory|A colour name
What does resolution 1920 by 1080 describe?|Full HD|4K|8K|Standard definition
What does OLED stand for?|Organic Light Emitting Diode|Optical Light Edge Display|Open LED Device|Ordered Light Emission Disk
Which file type is commonly used for photos?|JPEG|MP3|ZIP|TXT
Which file type is commonly used for music?|MP3|PNG|DOCX|CSV
What does a ZIP file do?|Compresses files together|Encrypts a network|Plays videos|Edits photos
Which keyboard layout is most common in English?|QWERTY|AZERTY|DVORAK|QWERTZ
Which key combination usually copies on Windows?|Ctrl+C|Ctrl+V|Ctrl+X|Ctrl+Z
What does Ctrl+Z usually do?|Undo|Redo|Save|Print
What is a Raspberry Pi?|A small single-board computer|A smartphone|A game engine|A web browser
What does a router do?|Passes traffic between networks|Stores websites|Draws graphics|Prints documents
What does a modem do?|Converts signals for your internet line|Cools a computer|Scans for viruses|Records audio
What is latency?|The delay before data arrives|The size of a file|The number of users|The screen brightness
What is bandwidth?|How much data can move per second|The width of a cable|The battery capacity|The screen size
What does a compiler do?|Turns source code into machine code|Designs web pages|Connects to Wi-Fi|Deletes viruses
What is an algorithm?|A set of steps to solve a problem|A kind of computer chip|A file format|A network cable
Which data structure works first in, first out?|Queue|Stack|Tree|Graph
Which data structure works last in, first out?|Stack|Queue|List|Set
What does Moore's law describe?|Transistor counts doubling over time|Internet speed limits|Battery ageing|Screen sizes
What is the main material of most computer chips?|Silicon|Copper|Carbon|Aluminium
Which company designs chips called Ryzen?|AMD|Intel|Nvidia|Qualcomm
What does OS stand for in computing?|Operating System|Online Service|Open Source|Output Signal
What does Ctrl+V usually do?|Paste|Copy|Cut|Select all
What is a cookie in a web browser?|A small piece of data a site stores|A type of virus|A screen saver|A download manager
''';

const triviaAi = r'''
What does LLM stand for?|Large Language Model|Long Logic Machine|Linear Learning Method|Layered Language Memory
What does the T in GPT stand for?|Transformer|Translator|Trainer|Tensor
What does the G in GPT stand for?|Generative|General|Global|Graphical
What does the P in GPT stand for?|Pre-trained|Predictive|Programmed|Parallel
Which company makes ChatGPT?|OpenAI|Google|Meta|Anthropic
Which company makes Claude?|Anthropic|OpenAI|Microsoft|Amazon
Which company makes Gemini?|Google|OpenAI|Apple|IBM
Which company released the Llama models?|Meta|Google|Anthropic|Baidu
Which 2017 paper introduced the Transformer?|Attention Is All You Need|Deep Residual Learning|Playing Atari with Deep RL|Generative Adversarial Nets
Who proposed a test of whether a machine can seem human?|Alan Turing|John McCarthy|Marvin Minsky|Claude Shannon
Who is credited with coining the term artificial intelligence?|John McCarthy|Alan Turing|Geoffrey Hinton|Norbert Wiener
In which decade was the Dartmouth AI workshop held?|1950s|1930s|1970s|1990s
Which chess computer beat Garry Kasparov in 1997?|Deep Blue|AlphaZero|Watson|Stockfish
Which program beat Lee Sedol at Go in 2016?|AlphaGo|Deep Blue|Watson|MuZero
Which company created AlphaGo?|DeepMind|OpenAI|IBM|Nvidia
Which IBM system won the quiz show Jeopardy!?|Watson|Deep Blue|Siri|Eliza
What was ELIZA, from the 1960s?|An early chatbot|A robot arm|A chess machine|A translation satellite
Which DeepMind system predicts protein shapes?|AlphaFold|AlphaGo|AlphaStar|AlphaTensor
In 2024 the Nobel Prize in Chemistry partly honoured work on what?|Protein structure prediction|Chess engines|Self-driving cars|Speech recognition
Who shared the 2024 Nobel Prize in Physics for neural network foundations?|Geoffrey Hinton|Sam Altman|Andrew Ng|Elon Musk
What is machine learning?|Computers learning patterns from data|Robots building robots|Writing rules by hand only|Speeding up hardware
What is deep learning based on?|Neural networks with many layers|Decision tables|Spreadsheets|Hand-written grammar
What are the adjustable numbers in a neural network called?|Weights|Pixels|Packets|Threads
What is training data?|Examples a model learns from|The app's user manual|A backup of the server|The model's output
What is inference?|Running a trained model to get answers|Collecting more data|Deleting a model|Labelling images
What is overfitting?|Learning the training data too closely|Using too little memory|Training too fast|Having too few weights
What is supervised learning?|Learning from labelled examples|Learning with a teacher robot|Learning without data|Learning only from rewards
What is unsupervised learning?|Finding patterns in unlabelled data|Learning with no computer|Training without checks by anyone|Copying another model
What is reinforcement learning?|Learning from rewards and penalties|Learning from textbooks|Repeating the same data|Compressing a model
In language models, what is a token?|A small piece of text|A password|A type of chip|A training server
What is a hallucination in AI?|A confident but made-up answer|A blurry image|A crashed server|A slow reply
What is a prompt?|The input you give a model|The model's memory chip|A training error|A safety licence
What is fine-tuning?|Further training on specific data|Cleaning the screen|Making a model smaller only|Restarting a server
What does RAG stand for?|Retrieval-Augmented Generation|Random Answer Generator|Rapid AI Gateway|Recursive Attention Graph
What is a context window?|How much text a model can consider at once|The app's screen|A training period|A privacy setting
Which hardware is most used to train large models?|GPUs|Sound cards|Hard drives|Modems
Which company is best known for GPUs used in AI?|Nvidia|Netflix|Adobe|Spotify
What does a diffusion model commonly generate?|Images|Electricity|Network routes|Passwords
What does a GAN stand for?|Generative Adversarial Network|General Automated Node|Graph Attention Net|Guided Answer Network
In a GAN, what competes with the generator?|The discriminator|The tokenizer|The router|The compiler
What does CNN stand for in AI?|Convolutional Neural Network|Central News Node|Coded Number Net|Continuous Node Network
CNNs are especially known for working with what?|Images|Spreadsheets|Passwords|Cables
What does NLP stand for?|Natural Language Processing|Neural Logic Program|New Learning Process|Network Layer Protocol
What is computer vision about?|Understanding images and video|Designing monitors|Fixing eyesight|Printing photos
What is speech recognition?|Turning speech into text|Making music|Recording calls|Translating signs
What is text-to-speech?|Turning writing into a spoken voice|Typing by talking|Summarising a book|Sending voice notes
What is an AI agent?|A model that takes actions towards a goal|A human salesperson|A type of antivirus|A screen robot only
What is AI alignment about?|Making AI act as people intend|Lining up servers|Sorting datasets|Aligning cameras
What is bias in an AI system?|Unfair tilt learned from data|A kind of battery|Extra memory|A faster chip
What is a deepfake?|Fake media made with AI|A very deep network|A hidden file|A secure message
What is a chatbot?|A program you converse with|A cooking robot|A typing keyboard|A phone plan
What is backpropagation used for?|Working out how to adjust weights|Sending emails back|Undoing a file delete|Cooling a chip
What is gradient descent?|A way to reduce error step by step|A type of graphics card|A screen effect|A data backup
What is a parameter in a model?|A learned number|A user setting screen|A network cable|A file name
What does "open weights" mean?|The trained model can be downloaded|The data centre is public|There are no rules|It runs without electricity
What is an embedding?|Numbers that capture meaning|A video player|A hidden advert|A kind of password
What is the field that builds machines that move and act?|Robotics|Optics|Acoustics|Ceramics
Which Apple voice assistant arrived with the iPhone 4S?|Siri|Alexa|Cortana|Bixby
Which company makes the Alexa assistant?|Amazon|Google|Apple|Samsung
Which Microsoft assistant was named after a game character?|Cortana|Siri|Clippy|Zira
Which AI image tool shares its name with a surrealist painter and a robot film?|DALL-E|Midjourney|Stable Diffusion|Firefly
Which of these is an image generator?|Midjourney|Wireshark|Kubernetes|Audacity
Which AI coding helper does GitHub offer?|Copilot|Clippy|Jarvis|Watson
What did Isaac Asimov write that are often quoted about robots?|Three Laws of Robotics|Ten Rules of Code|Laws of Motion|Robot Bill of Rights
In the film 2001, what is the computer called?|HAL 9000|JARVIS|Skynet|GLaDOS
In the Terminator films, what is the hostile AI called?|Skynet|HAL|Ultron|Mother
In Iron Man films, what is Tony Stark's first AI helper called?|JARVIS|FRIDAY|KITT|TARS
What is a CAPTCHA meant to tell apart?|Humans and bots|Two networks|Old and new phones|Images and text
Which is a common benchmark image dataset?|ImageNet|FaceBook|PixelBank|PhotoCloud
What is a dataset's label?|The correct answer attached to an example|The file's size|The author's signature|A price tag
What does "temperature" often control in a language model?|How varied the output is|How hot the chip runs|The reply length only|The language used
What is multimodal AI?|It handles more than one kind of input|It runs on many phones|It has many owners|It trains twice
What is model quantisation?|Storing weights with less precision to save space|Counting users|Measuring answers|Adding more layers
What is distillation in AI?|Training a small model to copy a larger one|Cooling data centres|Removing bad data|Splitting a network
What is a benchmark?|A standard test to compare models|A training computer|A chat history|A user rating app
What is zero-shot learning?|Doing a task without worked examples|Training with no computer|A model with no weights|An empty reply
What is few-shot prompting?|Giving a few examples in the prompt|Asking a few times|Using a small screen|Short answers only
Which search technique did chess engines rely on for decades?|Minimax with pruning|Bubble sort|Hash chaining|Ray tracing
What is a decision tree?|A model of branching yes or no questions|A database index only|A network diagram|A folder list
What is clustering?|Grouping similar items|Joining computers only|Sorting by date|Encrypting data
What is classification?|Assigning a category to an input|Keeping data secret|Ranking websites only|Numbering pages
What is regression used to predict?|A number|A colour name only|A password|A file type
What is an autonomous car?|One that can drive itself|One that only parks|An electric bus|A remote toy
What does AGI usually mean?|Artificial General Intelligence|Automated Graphics Interface|Applied Gradient Index|Advanced GPU Infrastructure
What is the "black box" problem?|It is hard to see why a model decided something|Servers are painted black|Data is deleted|Screens go dark
What is a training epoch?|One full pass through the training data|One second of compute|One user session|One model release
What is a learning rate?|How big each adjustment step is|How fast users learn|The price of training|The download speed
What is transfer learning?|Reusing what a model learned on another task|Moving files between phones|Copying a chip design|Sending data abroad
What is data augmentation?|Making extra examples by changing existing ones|Buying bigger disks|Adding more servers|Printing datasets
What is a neuron in a neural network?|A small unit that combines inputs|A real brain cell|A memory card|A cooling fan
What is an activation function for?|Adding non-linearity to a network|Turning the computer on|Starting a licence|Logging users in
What is RLHF short for?|Reinforcement Learning from Human Feedback|Real Language High Fidelity|Recursive Logic for Humans First|Rapid Learning with Hidden Features
What is a system prompt?|Instructions set before the conversation|The boot screen|An error message|A keyboard shortcut
What is tokenisation?|Splitting text into pieces for a model|Buying digital coins|Locking a phone|Signing a file
Which event in late 2022 brought chatbots to huge public attention?|The launch of ChatGPT|The launch of the iPhone|The first Go match|The Dartmouth workshop
Who is the chief executive most associated with OpenAI?|Sam Altman|Sundar Pichai|Satya Nadella|Tim Cook
Who co-founded DeepMind and shared the 2024 chemistry Nobel?|Demis Hassabis|Yann LeCun|Ilya Sutskever|Fei-Fei Li
Which field studies making computers understand human language?|Natural language processing|Cryptography|Computer graphics|Networking
What is a robot vacuum's room map mainly used for?|Planning where to clean|Charging faster|Playing music|Filtering air
What do people call AI built for one specific job?|Narrow AI|General AI|Super AI|Wide AI
''';

const triviaFilm = r'''
Who directed Jaws?|Steven Spielberg|George Lucas|Martin Scorsese|James Cameron
Who directed Titanic?|James Cameron|Ridley Scott|Peter Jackson|Steven Spielberg
Who directed the Lord of the Rings trilogy?|Peter Jackson|Guillermo del Toro|Sam Raimi|Chris Columbus
Who directed Inception?|Christopher Nolan|Denis Villeneuve|David Fincher|Zack Snyder
Who directed Pulp Fiction?|Quentin Tarantino|Joel Coen|Spike Lee|Oliver Stone
Who created Star Wars?|George Lucas|Gene Roddenberry|Steven Spielberg|J J Abrams
Who directed Psycho?|Alfred Hitchcock|Orson Welles|Stanley Kubrick|Billy Wilder
Who directed Spirited Away?|Hayao Miyazaki|Isao Takahata|Makoto Shinkai|Satoshi Kon
Who directed Parasite, winner of Best Picture?|Bong Joon-ho|Park Chan-wook|Ang Lee|Wong Kar-wai
Which studio made Toy Story?|Pixar|DreamWorks|Illumination|Blue Sky
Which film features a clownfish searching for his son?|Finding Nemo|Shark Tale|Luca|Ponyo
In The Lion King, what is the young lion called?|Simba|Nala|Scar|Mufasa
In Frozen, what is the snowman called?|Olaf|Sven|Kristoff|Hans
In Shrek, what is Shrek?|An ogre|A troll|A giant|A goblin
In Toy Story, what is the cowboy doll called?|Woody|Buzz|Rex|Jessie
Which film series features Hogwarts?|Harry Potter|Narnia|Percy Jackson|Twilight
Who wrote the Harry Potter books?|J K Rowling|Roald Dahl|C S Lewis|Suzanne Collins
In which film does a character say "May the Force be with you"?|Star Wars|Star Trek|Dune|Avatar
What colour pill does Neo take in The Matrix?|Red|Blue|Green|White
Which hero is also called Bruce Wayne?|Batman|Superman|Iron Man|Spider-Man
Which hero is also called Peter Parker?|Spider-Man|Ant-Man|Flash|Daredevil
Which hero is also called Tony Stark?|Iron Man|Captain America|Thor|Hawkeye
Which metal is Captain America's shield mostly made of?|Vibranium|Adamantium|Titanium|Mithril
Which actor played Jack in Titanic?|Leonardo DiCaprio|Brad Pitt|Johnny Depp|Matt Damon
Which actor played Iron Man in the Marvel films?|Robert Downey Jr|Chris Evans|Chris Hemsworth|Mark Ruffalo
Which actor played Captain Jack Sparrow?|Johnny Depp|Orlando Bloom|Hugh Jackman|Russell Crowe
Which actor played Forrest Gump?|Tom Hanks|Tom Cruise|Kevin Costner|Bill Murray
In which film is there a theme park with cloned dinosaurs?|Jurassic Park|King Kong|Godzilla|The Lost City
Which film is set on the moon Pandora?|Avatar|Interstellar|Alien|Gravity
Which musical film features the song "Let It Go"?|Frozen|Moana|Tangled|Encanto
What is the name of the toy space ranger?|Buzz Lightyear|Star-Lord|Flash Gordon|Zurg
Which film features a rat who cooks?|Ratatouille|Flushed Away|Stuart Little|The Tale of Despereaux
Which film features a house lifted by balloons?|Up|Coco|Soul|Brave
In Coco, which festival is central?|Day of the Dead|Carnival|Diwali|Lunar New Year
Which TV series has the Iron Throne?|Game of Thrones|Vikings|The Witcher|The Crown
Which TV series follows a chemistry teacher who makes drugs?|Breaking Bad|Ozark|Narcos|Dexter
In Friends, what is the coffee house called?|Central Perk|Monk's|The Peach Pit|Luke's
Which sitcom is set at a paper company in Scranton?|The Office|Parks and Recreation|Brooklyn Nine-Nine|Community
Which animated family lives in Springfield?|The Simpsons|Family Guy|The Flintstones|The Jetsons
What is the Simpsons' baby called?|Maggie|Lisa|Marge|Patty
Which series features the town of Hawkins?|Stranger Things|Dark|Twin Peaks|Riverdale
Which series has a deadly playground game for cash?|Squid Game|Alice in Borderland|The Maze|Money Heist
Which detective lives at 221B Baker Street?|Sherlock Holmes|Hercule Poirot|Columbo|Miss Marple
Which spy is known as 007?|James Bond|Jason Bourne|Ethan Hunt|Austin Powers
Which band was John Lennon in?|The Beatles|The Rolling Stones|The Who|Queen
Who was the lead singer of Queen?|Freddie Mercury|David Bowie|Mick Jagger|Robert Plant
Who is called the King of Pop?|Michael Jackson|Prince|Elvis Presley|Justin Timberlake
Who is called the King of Rock and Roll?|Elvis Presley|Chuck Berry|Buddy Holly|Little Richard
Which singer released the album 1989?|Taylor Swift|Katy Perry|Lorde|Adele
Which singer released the albums 19, 21 and 25?|Adele|Sam Smith|Amy Winehouse|Duffy
Who sang "Shape of You"?|Ed Sheeran|Shawn Mendes|Harry Styles|Charlie Puth
Which group recorded "Dynamite" and "Butter"?|BTS|EXO|Blackpink|Big Bang
Who sang "Rolling in the Deep"?|Adele|Beyonce|Rihanna|Sia
Who sang "Billie Jean"?|Michael Jackson|Stevie Wonder|Lionel Richie|Prince
Who sang "Bohemian Rhapsody" originally?|Queen|The Eagles|Pink Floyd|Genesis
Which band recorded "Hotel California"?|Eagles|Fleetwood Mac|Toto|Journey
Which band recorded "Yellow" and "Viva la Vida"?|Coldplay|Keane|Muse|Oasis
Which band recorded "Smells Like Teen Spirit"?|Nirvana|Pearl Jam|Soundgarden|Green Day
Which Jamaican singer is famous for reggae?|Bob Marley|Jimi Hendrix|Sam Cooke|Marvin Gaye
Which composer wrote the Fifth Symphony with its famous four-note opening?|Beethoven|Mozart|Bach|Haydn
Which composer wrote The Four Seasons?|Vivaldi|Handel|Chopin|Liszt
Which composer wrote Swan Lake?|Tchaikovsky|Stravinsky|Prokofiev|Debussy
Which composer wrote The Magic Flute?|Mozart|Verdi|Wagner|Puccini
How many lines are on a standard music staff?|5|4|6|7
How many strings does a standard guitar have?|6|4|5|8
How many keys does a standard piano have?|88|76|61|100
Which instrument does a drummer's snare belong to?|Percussion|Brass|Woodwind|Strings
Which of these is a woodwind instrument?|Clarinet|Trumpet|Cello|Trombone
Which awards are given for films by the American Academy?|Oscars|Grammys|Emmys|Tonys
Which awards honour music recordings in the US?|Grammys|Oscars|Emmys|BAFTAs
Which awards honour television in the US?|Emmys|Tonys|Grammys|Golden Globes only
Which French city hosts a famous film festival?|Cannes|Nice|Lyon|Avignon
What is India's Hindi film industry nicknamed?|Bollywood|Nollywood|Tollywood only|Lollywood
What is Nigeria's film industry nicknamed?|Nollywood|Bollywood|Hallyuwood|Kollywood
What are Japanese animated works commonly called?|Anime|Manhwa|Manga|Claymation
In which anime does Goku fight?|Dragon Ball|Naruto|Bleach|One Piece
In which anime is the hero a ninja with a nine-tailed fox?|Naruto|Inuyasha|Gintama|Fairy Tail
Which anime follows a rubber-bodied pirate?|One Piece|Black Clover|Toriko|Vinland Saga
What is Pikachu's type?|Electric|Fire|Water|Grass
Which video game plumber wears red?|Mario|Luigi|Wario|Sonic
Which blue hedgehog runs very fast?|Sonic|Crash|Spyro|Rayman
In which game do players build with blocks and fight creepers?|Minecraft|Roblox Studio|Terraria|Fortnite
Which series features a hero named Link?|The Legend of Zelda|Final Fantasy|Metroid|Fire Emblem
Which game has battle royale and building?|Fortnite|Tetris|Celeste|Portal
Which puzzle game drops four-block shapes?|Tetris|Pac-Man|Snake|Bejeweled
What does Pac-Man eat while avoiding ghosts?|Dots|Stars|Rings|Coins
Which film won fame for the line "I'll be back"?|The Terminator|RoboCop|Predator|Die Hard
Which film features the ship Black Pearl?|Pirates of the Caribbean|Master and Commander|Hook|Moana
Which film has a volleyball named Wilson?|Cast Away|Life of Pi|The Beach|Top Gun
Which 1994 film is about life in Shawshank prison?|The Shawshank Redemption|The Green Mile|Escape from Alcatraz|Papillon
Which film trilogy stars a hobbit named Frodo?|The Lord of the Rings|The Chronicles of Narnia|Willow|Eragon
What is the name of Harry Potter's owl?|Hedwig|Errol|Crookshanks|Scabbers
What is the fictional African nation in Black Panther?|Wakanda|Zamunda|Genovia|Latveria
Which green hero gets stronger when angry?|Hulk|Green Lantern|Beast Boy|Drax
Which Disney heroine has very long magical hair?|Rapunzel|Ariel|Belle|Jasmine
Which Disney film follows a girl who sails the ocean to save her island?|Moana|Mulan|Pocahontas|Raya
Which film features a robot collecting rubbish on Earth?|WALL-E|Big Hero 6|The Iron Giant|Robots
Which film features a young wizard with a lightning scar?|Harry Potter|The Hobbit|Stardust|Matilda
What is the name of the ogre's talking companion in Shrek?|Donkey|Puss|Gingy|Dragon
Which instrument did Jimi Hendrix famously play?|Electric guitar|Saxophone|Violin|Drums
''';

const triviaSport = r'''
How many players does a football (soccer) team have on the pitch?|11|10|9|12
How many players does a cricket team have on the field?|11|10|12|9
How many players does a basketball team have on court?|5|6|7|4
How many players does a volleyball team have on court?|6|5|7|8
How many players does a rugby union team field?|15|13|11|12
How many players does a rugby league team field?|13|15|11|12
How many players does a baseball team have in the field?|9|11|10|8
How many players does a netball team have on court?|7|5|6|8
How long is a standard football match, without added time?|90 minutes|80 minutes|60 minutes|120 minutes
How often is the men's FIFA World Cup held?|Every 4 years|Every 2 years|Every 3 years|Every 5 years
How often are the Summer Olympics held?|Every 4 years|Every 2 years|Every year|Every 6 years
How many rings are on the Olympic flag?|5|4|6|7
Which country won the first football World Cup in 1930?|Uruguay|Brazil|Italy|Argentina
Which country has won the most men's football World Cups?|Brazil|Germany|Italy|Argentina
Which country won the 2022 men's football World Cup?|Argentina|France|Croatia|Morocco
Which country won the 2018 men's football World Cup?|France|Croatia|Belgium|England
In which country did football's modern rules begin?|England|Spain|Italy|Scotland only
Which sport uses a shuttlecock?|Badminton|Squash|Tennis|Pelota
Which sport uses a puck?|Ice hockey|Field hockey|Polo|Lacrosse
In which sport can you score a home run?|Baseball|Cricket|Softball cricket|Handball
In which sport is a "slam dunk" made?|Basketball|Volleyball|Handball|Netball
In which sport can you hit a "six"?|Cricket|Baseball|Golf|Hockey
In which sport is the term "love" used for zero?|Tennis|Golf|Boxing|Rowing
What is one under par called in golf?|Birdie|Eagle|Bogey|Albatross
What is two under par called in golf?|Eagle|Birdie|Bogey|Par
What is one over par called in golf?|Bogey|Birdie|Eagle|Ace
How many holes are in a standard round of golf?|18|9|12|20
What is the maximum break in snooker without fouls given?|147|155|100|180
What is the highest score with three darts?|180|150|170|200
How many pins are set up in ten-pin bowling?|10|9|12|15
What is a perfect score in ten-pin bowling?|300|100|200|500
How long is an Olympic swimming pool?|50 metres|25 metres|100 metres|40 metres
How long is a marathon, about?|42 kilometres|21 kilometres|50 kilometres|36 kilometres
How long is one lap of a standard athletics track?|400 metres|200 metres|500 metres|800 metres
Which athlete set the 100 metres world record of 9.58 seconds?|Usain Bolt|Carl Lewis|Tyson Gay|Yohan Blake
Which swimmer won a record 23 Olympic gold medals?|Michael Phelps|Mark Spitz|Ian Thorpe|Ryan Lochte
Which boxer was known for "float like a butterfly, sting like a bee"?|Muhammad Ali|Mike Tyson|Joe Frazier|George Foreman
Which basketball player is nicknamed "Air"?|Michael Jordan|Magic Johnson|Kobe Bryant|Shaquille O'Neal
Which footballer is nicknamed CR7?|Cristiano Ronaldo|Lionel Messi|Neymar|Kylian Mbappe
Which country is Lionel Messi from?|Argentina|Spain|Brazil|Uruguay
Which Brazilian footballer won three World Cups?|Pele|Ronaldo|Romario|Zico
Who has scored 100 international centuries in cricket?|Sachin Tendulkar|Virat Kohli|Ricky Ponting|Brian Lara
Which tennis tournament is played on grass in London?|Wimbledon|US Open|French Open|Australian Open
Which Grand Slam tennis event is played on clay?|French Open|Wimbledon|US Open|Australian Open
How many Grand Slam tennis tournaments are there each year?|4|3|5|6
Which tennis player is famous for dominance on clay at Roland Garros?|Rafael Nadal|Roger Federer|Novak Djokovic|Andy Murray
Which cycling race is famous for its yellow jersey?|Tour de France|Giro d'Italia|Vuelta a Espana|Paris-Roubaix
What colour jersey leads the Giro d'Italia?|Pink|Yellow|Red|Green
In which sport is the America's Cup contested?|Sailing|Golf|Rowing|Horse racing
In which sport is the Ryder Cup contested?|Golf|Tennis|Cricket|Polo
In which sport is the Davis Cup contested?|Tennis|Golf|Badminton|Table tennis
In which sport is the Stanley Cup awarded?|Ice hockey|American football|Baseball|Basketball
What is the championship game of American football called?|Super Bowl|World Series|Stanley Cup|Grand Final
What is baseball's championship series called?|World Series|Super Bowl|Pennant Cup|Diamond Final
Which country are the Ashes contested between, along with England?|Australia|India|South Africa|New Zealand
Which sport has positions called scrum-half and fly-half?|Rugby|Hockey|Water polo|Handball
In which sport do you "serve" and "spike"?|Volleyball|Basketball|Squash|Fencing
Which sport uses foil, epee and sabre?|Fencing|Archery|Karate|Gymnastics
Which martial art's name means "the way of the empty hand"?|Karate|Judo|Taekwondo|Aikido
Judo comes from which country?|Japan|China|Korea|Thailand
Taekwondo comes from which country?|Korea|Japan|China|Vietnam
Which sport is Thailand's traditional "art of eight limbs"?|Muay Thai|Capoeira|Sambo|Wushu
Capoeira comes from which country?|Brazil|Portugal|Angola only|Cuba
How many squares are on a chess board?|64|81|100|36
Which chess piece moves only diagonally?|Bishop|Rook|Knight|King
Which chess piece moves in an L shape?|Knight|Queen|Pawn|Bishop
Who became world chess champion in 2013?|Magnus Carlsen|Viswanathan Anand|Vladimir Kramnik|Fabiano Caruana
How high is a basketball hoop, in feet?|10|8|12|9
How far is the penalty spot from goal in football?|12 yards|10 yards|18 yards|6 yards
What colour card sends a football player off?|Red|Yellow|Blue|Black
How many points is a try worth in rugby union?|5|4|3|7
How many points is a touchdown worth in American football?|6|7|5|3
How many sets does a player need to win a men's Grand Slam match?|3|2|4|5
How many balls are bowled in a standard cricket over?|6|5|8|4
How long is a cricket pitch between the wickets?|22 yards|18 yards|25 yards|20 yards
In which sport is a "hat-trick" commonly said for three goals?|Football|Swimming|Rowing|Weightlifting
Which Olympic sport combines cross-country skiing and shooting?|Biathlon|Triathlon|Pentathlon|Decathlon
How many events are in a decathlon?|10|7|12|5
How many events are in a heptathlon?|7|5|10|8
What are the three parts of a standard triathlon?|Swim, bike, run|Run, row, ride|Swim, ski, run|Bike, climb, swim
In which sport would you perform a "clean and jerk"?|Weightlifting|Wrestling|Gymnastics|Shot put
Which apparatus is used only by women in artistic gymnastics?|Balance beam|Rings|Pommel horse|Parallel bars
Which sport is played on horseback with mallets?|Polo|Croquet|Hurling|Lacrosse
Hurling is a traditional sport of which country?|Ireland|Scotland|Wales|Iceland
Which sport uses brooms on ice?|Curling|Bobsleigh|Luge|Skeleton
Which motor sport has drivers' and constructors' championships?|Formula One|Drag racing|Karting only|Speedway
What flag ends a motor race?|Chequered|Green|Yellow|Blue
Which city hosted the 2012 Summer Olympics?|London|Beijing|Rio de Janeiro|Tokyo
Which city hosted the 2016 Summer Olympics?|Rio de Janeiro|London|Athens|Paris
Which city hosted the 2008 Summer Olympics?|Beijing|Sydney|Athens|Seoul
Which city hosted the 2024 Summer Olympics?|Paris|Tokyo|Los Angeles|Madrid
In which sport do players use a racket and can hit off the walls in a closed court?|Squash|Badminton|Table tennis|Pickleball
What is the small ball target in bowls or petanque called?|Jack|Jill|Cue|Pin
Which sport has a "peloton"?|Road cycling|Sailing|Fencing|Diving
Which swimming stroke is usually fastest?|Front crawl|Breaststroke|Backstroke|Butterfly
What is a score of zero all in tennis called?|Love all|Deuce|Nil all|Advantage
What is 40 all called in tennis?|Deuce|Love|Set point|Let
How many minutes is each quarter in an NBA game?|12|10|15|20
How many players from one team are on a tennis court in doubles?|2|1|3|4
In which sport is a "strike" knocking down every pin?|Bowling|Curling|Darts|Billiards
''';
