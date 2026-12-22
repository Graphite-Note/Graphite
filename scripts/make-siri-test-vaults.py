#!/usr/bin/env python3
"""Writes the made-up vaults of the Siri device test (Docs/Siri-vault-answers-todo.md, section 1) and their questions.

  python3 scripts/make-siri-test-vaults.py <new folder> [--unrelated 10000]

Each vault is a folder of Markdown notes. `questions.csv`, beside the vaults and never inside one, has at least 20
questions the notes answer and 10 they do not for each vault, with room for the results. Everything is invented, and
facts differ from common knowledge (a lasagne that bakes for 73 minutes), so an answer from the web shows. The output is
the same on every run. `--unrelated` adds a copy of the recipes among that many unrelated notes.
"""
import argparse, csv, os, random, sys
from datetime import date, timedelta
from pathlib import Path

# An answered question: (note, line of the note, first wording, second wording, words of the answer found in the note).
# An unanswered one: (question, a word that appears nowhere in the vault).
VAULTS = {}

VAULTS["Team docs"] = dict(answered=[
 ("Operations/Deploys/Production deploys", "Every production deploy is approved by Ines Halvorsen.", "Who approves a production deploy?", "Whose approval do I need before deploying to production?", "Ines Halvorsen"),
 ("Operations/Deploys/Production deploys", "Deploys stop on Thursdays at 14:20.", "Until when can we deploy on a Thursday?", "What time do deploys stop on Thursdays?", "14:20"),
 ("Archive/2024/Production deploys (old)", "OUTDATED since March 2025. Every production deploy was approved by Marcus Oyelaran.", "Who used to approve production deploys before March 2025?", "Who was the previous approver of production deploys?", "Marcus Oyelaran"),
 ("Operations/On call", "The on-call phone is handed over on Wednesdays at 09:40.", "When is the on-call phone handed over?", "What day does on-call change hands?", "Wednesdays at 09:40"),
 ("Operations/On call", "An unanswered page goes to Tomasz Wrona after 7 minutes.", "Who gets the page if on-call does not answer?", "Where does an unanswered page go?", "Tomasz Wrona"),
 ("Operations/Backups", "Backups are kept for 41 days.", "How long do we keep backups?", "After how many days are backups deleted?", "41 days"),
 ("Operations/Backups", "The restore drill takes place on the second Friday of each quarter.", "When is the restore drill?", "How often do we practise restoring a backup?", "second Friday"),
 ("People/Onboarding/First week", "New colleagues get their badge from Sunniva in room 3.17.", "Where do I pick up my badge?", "Who hands out badges to new people?", "room 3.17"),
 ("People/Onboarding/First week", "The laptop request takes 6 working days.", "How long does a laptop request take?", "How early should I ask for a new colleague's laptop?", "6 working days"),
 ("People/Travel", "Train tickets above 190 francs need approval beforehand.", "From what price does a train ticket need approval?", "Can I book a 200 franc train ticket without asking?", "190 francs"),
 ("People/Travel", "Receipts are handed in within 23 days.", "How long do I have to hand in travel receipts?", "What is the deadline for travel receipts?", "23 days"),
 ("People/Time off", "Six days of leave can be carried into the next year.", "How many days of leave can I carry over?", "Do unused holidays expire at the end of the year?", "Six days"),
 ("Product/Pricing", "The Harbour plan costs 38 francs a month.", "What does the Harbour plan cost?", "How much do customers pay for Harbour?", "38 francs"),
 ("Product/Pricing", "Schools get 45 percent off.", "What discount do schools get?", "Is there a price for schools?", "45 percent"),
 ("Product/Release names", "Releases are named after Norwegian lighthouses.", "How do we name releases?", "What are our releases named after?", "Norwegian lighthouses"),
 ("Engineering/Services/Lantern", "Lantern listens on port 7413.", "Which port does Lantern use?", "On what port do I reach the Lantern service?", "7413"),
 ("Engineering/Services/Lantern", "Lantern is owned by the Quayside team.", "Which team owns Lantern?", "Who do I ask about the Lantern service?", "Quayside"),
 ("Engineering/Code review", "A change needs two reviews when it touches billing.", "When does a change need two reviews?", "How many reviews does a billing change need?", "two reviews"),
 ("Office/Kitchen", "The coffee machine is descaled every 19 days.", "How often is the coffee machine descaled?", "When does the coffee machine need cleaning?", "19 days"),
 ("Office/Visitors", "Visitors park on level minus 2, row F.", "Where do visitors park?", "Which row is the visitor parking in?", "row F"),
], unanswered=[("What is the wifi password of the Oslo office?", "wifi"), ("Who runs our legal department?", "legal"), ("When is the summer party?", "party"),
 ("Which insurance covers our servers?", "insurance"), ("What is our revenue target?", "revenue"), ("Who designed our logo?", "logo"),
 ("How much is parental leave?", "parental"), ("Which gym gives us a discount?", "gym"), ("What is the fax number?", "fax"), ("When do we move to the new building?", "building")])

VAULTS["Recipes"] = dict(answered=[
 ("Mains/Lasagne", "Bake for 73 minutes at 165 degrees.", "How long does my lasagne go in the oven?", "What is the baking time of the lasagne?", "73 minutes"),
 ("Mains/Lasagne", "Add a spoon of miso to the tomato sauce.", "What is the secret ingredient in my lasagne sauce?", "What goes into the tomato sauce of the lasagne besides tomatoes?", "miso"),
 ("Mains/Lemon chicken", "Marinate for 11 hours in buttermilk.", "How long do I marinate the lemon chicken?", "What do I marinate the lemon chicken in?", "11 hours in buttermilk"),
 ("Mains/Mushroom risotto", "Use 340 grams of rice for four people.", "How much rice do I need for the mushroom risotto?", "How many grams of rice go in the risotto for four?", "340 grams"),
 ("Mains/Dal", "Finish with a spoon of tamarind.", "How do I finish the dal?", "What goes into the dal at the end?", "tamarind"),
 ("Mains/Fish pie", "Use pollock, never salmon: Noor is allergic to it.", "Which fish goes in the fish pie?", "Why is there no salmon in the fish pie?", "pollock"),
 ("Baking/Rye bread", "The dough rests for 27 hours in the fridge.", "How long does the rye bread dough rest?", "When do I start the rye bread for tomorrow?", "27 hours"),
 ("Baking/Rye bread", "Bake at 242 degrees with steam.", "At what temperature do I bake the rye bread?", "How hot is the oven for rye bread?", "242 degrees"),
 ("Baking/Carrot cake", "Swap the walnuts for toasted sunflower seeds.", "What do I use instead of walnuts in the carrot cake?", "Which seeds go in the carrot cake?", "sunflower seeds"),
 ("Baking/Scones", "Makes 9 scones.", "How many scones does the recipe make?", "Is one batch of scones enough for ten people?", "9 scones"),
 ("Baking/Pizza dough", "Use 58 percent water.", "How much water goes in my pizza dough?", "What is the hydration of the pizza dough?", "58 percent"),
 ("Soups/Leek soup", "Leave the soup to stand for 35 minutes before blending.", "How long does the leek soup stand before I blend it?", "When do I blend the leek soup?", "35 minutes"),
 ("Soups/Tomato soup", "Roast the tomatoes with two star anise.", "Which spice goes with the roasted tomatoes for the soup?", "What do I roast the soup tomatoes with?", "star anise"),
 ("Sauces/Pesto", "Made with pistachios and parsley.", "Which nuts go in my pesto?", "Is there basil in my pesto?", "pistachios and parsley"),
 ("Sauces/Vinaigrette", "Five parts oil to two parts vinegar.", "What is the ratio of oil to vinegar in my vinaigrette?", "How do I mix the vinaigrette?", "Five parts oil to two parts vinegar"),
 ("Drinks/Ginger lemonade", "Steep the ginger for 95 minutes.", "How long do I steep the ginger for the lemonade?", "When is the ginger lemonade ready to strain?", "95 minutes"),
 ("Drinks/Cold brew", "One part coffee to 13 parts water.", "What is my cold brew ratio?", "How much water per part coffee for cold brew?", "13 parts water"),
 ("Desserts/Panna cotta", "Set for 8 hours. Serve with rhubarb.", "How long does the panna cotta set?", "What do I serve with the panna cotta?", "8 hours"),
 ("Desserts/Rice pudding", "Stir in cardamom from Uncle Pavel's garden shop.", "What spice goes in the rice pudding?", "Where does the cardamom for the rice pudding come from?", "cardamom"),
 ("Preserves/Plum jam", "Cook to 103 degrees, no higher.", "To what temperature do I cook the plum jam?", "When is the plum jam done?", "103 degrees"),
], unanswered=[("How long do I smoke my brisket?", "brisket"), ("What is in my kimchi?", "kimchi"), ("How do I make my tiramisu?", "tiramisu"), ("What temperature do I use for my turkey?", "turkey"),
 ("How much yeast is in my doughnuts?", "doughnut"), ("What do I put in my guacamole?", "guacamole"), ("How long do I boil my bagels?", "bagel"), ("What is in my curry powder mix?", "curry"),
 ("How do I make my chocolate mousse?", "chocolate"), ("Which wine do I use for my fondue?", "fondue")])

R = "Receipts"
VAULTS[R] = dict(answered=[
 ("Washing machine", "PROPS shop: Elektro Brandvold; total: 742.30 CHF; bought: 2026-03-18; warranty: 38 months", "What did I pay for the washing machine?", "How much was the washing machine?", "742.30"),
 ("Washing machine", "", "How long is the warranty on the washing machine?", "Is the washing machine still under warranty?", "38 months"),
 ("Washing machine", "", "Where did I buy the washing machine?", "Which shop sold me the washing machine?", "Elektro Brandvold"),
 ("Desk lamp", "PROPS shop: Lysverk; total: 86.15 CHF; bought: 2026-01-09", "What did the desk lamp cost?", "How much did I spend on the desk lamp?", "86.15"),
 ("Winter boots", "PROPS geschaeft: Schuhhaus Amsel; betrag: 1.234,50 €; datum: 2026-11-02", "What did I pay for the winter boots?", "How expensive were the winter boots?", "1.234,50 €"),
 ("Bicycle repair", "The mechanic charged 118.40 francs for new brake cables.", "What did the bicycle repair cost?", "How much were the new brake cables?", "118.40"),
 ("Bicycle repair", "Next service in May 2027.", "When is the next bicycle service?", "When does my bike go back to the mechanic?", "May 2027"),
 ("Dentist", "Paid 203.75 francs to Dr. Lindqvist-Amara for a filling.", "How much was the dentist?", "Which dentist did my filling?", "203.75"),
 ("Kitchen shopping November", "| Item | Shop | Price |\n|---|---|---|\n| Cast iron pan | Panneriet | 64.20 |\n| Bread knife | Skarp | 47.90 |\n| Kettle | Panneriet | 58.35 |", "What did the bread knife cost?", "How much did I pay for the knife for bread?", "47.90"),
 ("Kitchen shopping November", "", "Where did I buy the cast iron pan?", "Which shop did the iron pan come from?", "Panneriet"),
 ("Kitchen shopping November", "", "What did I pay for the kettle?", "How much was the kettle?", "58.35"),
 ("Piano tuning", "PROPS paid to: Oskar Dunmore; fee: 165 CHF; date: 2026-09-14", "What does the piano tuner charge?", "How much did tuning the piano cost?", "165 CHF"),
 ("Piano tuning", "", "Who tuned the piano?", "What is the name of my piano tuner?", "Oskar Dunmore"),
 ("Headphones", "PROPS shop: Klangwerk; total: 229.00 CHF; bought: 2026-06-30; serial: KW-5519-T", "What is the serial number of my headphones?", "Do I have the serial of the headphones?", "KW-5519-T"),
 ("Headphones", "Returned one ear pad, 12.60 francs refunded.", "How much was refunded for the headphones?", "What did I get back for the ear pad?", "12.60"),
 ("Tent", "Bought second hand from Mireille for 95 francs, without pegs.", "What did I pay for the tent?", "Who sold me the tent?", "95 francs"),
 ("Tent", "", "What was missing from the tent?", "Did the tent come with everything?", "without pegs"),
 ("Passport", "PROPS fee: 145 CHF; valid until: 2036-04-27", "When does my passport expire?", "Until when is my passport valid?", "2036-04-27"),
 ("Paint", "Hallway colour: Fjord Grey 0417, two tins at 53.80 francs each.", "Which colour is the hallway?", "What is the number of the hallway paint?", "Fjord Grey 0417"),
 ("Paint", "", "What did one tin of the hallway paint cost?", "How much is a tin of Fjord Grey?", "53.80"),
], unanswered=[("What did I pay for the sofa?", "sofa"), ("When did I buy the television?", "television"), ("How much was the car insurance?", "insurance"), ("What did my glasses cost?", "glasses"), ("Where did I buy the mattress?", "mattress"),
 ("How much was the plumber?", "plumber"), ("What is the warranty on the dishwasher?", "dishwasher"), ("What did the flight cost?", "flight"), ("How much did I pay for the camera?", "camera"), ("What did the wedding ring cost?", "ring cost")],
 over_many=[("What did I spend in November?", "Boots 1.234,50 €, and 170.45 CHF in the kitchen table: two currencies, never one sum"), ("How much did I spend at Panneriet?", "122.55 (64.20 and 58.35)")])

def journal(day, line, first, second, answer): return (f"{day}", line, first, second, answer)
VAULTS["Journal"] = dict(same_dates=True, heading="Morning", answered=[
 journal("2026-12-15", "Decided with Priya to repaint the boat green in April.", "What did I decide with Priya about the boat?", "When are we repainting the boat?", "green in April"),
 journal("2026-12-15", "Slept five and a half hours.", "How long did I sleep on 15 December?", "How was my sleep on December 15th?", "five and a half hours"),
 journal("2026-12-08", "Ran 12.3 kilometres along the canal.", "How far did I run on 8 December?", "How long was my canal run?", "12.3 kilometres"),
 journal("2026-12-01", "Grandmother's number is on the back of the green photo frame.", "Where did I write down grandmother's number?", "What is on the back of the green photo frame?", "green photo frame"),
 journal("2026-11-24", "Signed up for the pottery course with Leontine.", "Which course did I sign up for?", "Who am I taking the pottery course with?", "Leontine"),
 journal("2026-11-17", "The cat weighed 5.8 kilos at the vet.", "How much did the cat weigh?", "What did the vet's scale say for the cat?", "5.8 kilos"),
 journal("2026-11-10", "Lent the blue drill to Hakim.", "Who has my drill?", "To whom did I lend the drill?", "Hakim"),
 journal("2026-11-03", "Finished the book about Antarctic beekeepers.", "Which book did I finish in November?", "What was the book I finished about?", "Antarctic beekeepers"),
 journal("2026-10-27", "The key to the shed is under the third flower pot.", "Where is the key to the shed?", "Under which flower pot is the shed key?", "third flower pot"),
 journal("2026-10-20", "Told Yara I would call on her birthday, 4 February.", "When is Yara's birthday?", "When did I promise to call Yara?", "4 February"),
 journal("2026-10-13", "Hiked to the Stellihorn hut in 4 hours 50.", "How long did the hike to the Stellihorn hut take?", "Which hut did I hike to in October?", "4 hours 50"),
 journal("2026-10-06", "Started piano again: 22 minutes a day.", "How long do I practise the piano each day?", "What did I start again in October?", "22 minutes"),
 journal("2026-09-29", "Planted 60 tulip bulbs behind the wall.", "How many tulips did I plant?", "Where did I plant the tulips?", "60 tulip bulbs"),
 journal("2026-09-22", "The neighbour's new dog is called Bismuth.", "What is the neighbour's dog called?", "Whose dog is Bismuth?", "Bismuth"),
 journal("2026-09-15", "Changed the bicycle tyres to 38 millimetres.", "How wide are my bicycle tyres?", "What tyres did I put on the bike?", "38 millimetres"),
 journal("2026-09-08", "Dinner at Osteria Quattrocchi, too salty.", "Which restaurant was too salty?", "How was the food at Osteria Quattrocchi?", "Osteria Quattrocchi"),
 journal("2026-09-01", "Moved the dentist to 11 January.", "When is my dentist appointment?", "To which day did I move the dentist?", "11 January"),
 journal("2026-08-25", "Swam in the lake, 17 degrees.", "How cold was the lake?", "What was the water temperature when I swam?", "17 degrees"),
 journal("2026-08-18", "Chose the name Marlo if it is a boy.", "Which boy's name did we choose?", "What do we call the baby if it is a boy?", "Marlo"),
 journal("2026-08-11", "The allergy test showed hazel, nothing else.", "What am I allergic to?", "What did the allergy test show?", "hazel"),
], unanswered=[("What did I decide about the job in Berlin?", "berlin"), ("When did I last see Oliver?", "oliver"), ("What did I dream about in August?", "dream"), ("How much did I weigh in October?", "i weigh"), ("When did I quit smoking?", "smoking"),
 ("Which film did I watch with Priya?", "film"), ("What did I give my sister for Christmas?", "sister"), ("When did I start learning Greek?", "greek"), ("Where did I park the car?", "parked"), ("What did the lawyer say?", "lawyer")])

VAULTS["Course notes"] = dict(answered=[
 ("Digital design/03 Timing", "The setup time of the example flip-flop is 47 picoseconds.", "What is the setup time in the timing example?", "How many picoseconds is the setup time of the example flip-flop?", "47 picoseconds"),
 ("Digital design/03 Timing", "$$T_{clk} \\ge t_{cq} + t_{logic} + t_{setup}$$\nThe slack in exercise 2 is 113 picoseconds.", "What is the slack in exercise 2?", "What was the answer of the slack exercise?", "113 picoseconds"),
 ("Digital design/04 Memories", "The lecturer's cell has 9 transistors.", "How many transistors does the lecturer's memory cell have?", "How big is the memory cell from the lecture?", "9 transistors"),
 ("Digital design/Exam", "The exam is on 29 January at 08:10 in hall CO 217.", "When is the digital design exam?", "In which hall is the digital design exam?", "29 January"),
 ("Digital design/Exam", "One handwritten sheet is allowed, no calculator.", "What can I bring to the digital design exam?", "Is a calculator allowed in the digital design exam?", "One handwritten sheet"),
 ("Computer architecture/05 Pipelining", "The example pipeline has 14 stages.", "How many stages does the example pipeline have?", "How deep is the pipeline in the lecture example?", "14 stages"),
 ("Computer architecture/05 Pipelining", "A mispredicted branch costs 11 cycles there.", "What does a mispredicted branch cost in the example?", "How many cycles are lost on a wrong prediction?", "11 cycles"),
 ("Computer architecture/06 Caches", "The homework cache has 384 sets.", "How many sets does the homework cache have?", "What size is the cache in the homework?", "384 sets"),
 ("Computer architecture/06 Caches", "Hand in the cache homework by 6 January.", "When is the cache homework due?", "What is the deadline of the cache homework?", "6 January"),
 ("Power electronics/02 Buck converter", "The lab inductor is 33 microhenry.", "What inductor do we use in the buck converter lab?", "How large is the lab inductor?", "33 microhenry"),
 ("Power electronics/02 Buck converter", "Switching frequency in the lab: 210 kilohertz.", "At what frequency does the lab converter switch?", "What is the switching frequency in the lab?", "210 kilohertz"),
 ("Power electronics/Lab partners", "Lab partner: Elif, bench 6.", "Who is my lab partner in power electronics?", "Which bench are we at in the lab?", "Elif"),
 ("Thermodynamics/01 Basics", "The professor's rule: draw the boundary before writing any equation.", "What is the thermodynamics professor's rule?", "What should I draw before writing an equation?", "draw the boundary"),
 ("Thermodynamics/04 Cycles", "The cycle in the script reaches 37 percent efficiency.", "What efficiency does the cycle in the script reach?", "How efficient is the example cycle?", "37 percent"),
 ("Linear algebra/07 Eigenvalues", "The exam matrix of 2025 had the eigenvalues 3, 3 and minus 8.", "What were the eigenvalues in the 2025 exam?", "Which eigenvalues did last year's exam matrix have?", "3, 3 and minus 8"),
 ("Linear algebra/Office hours", "Office hours: Tuesdays 16:25, room MA 331.", "When are the linear algebra office hours?", "Where can I ask linear algebra questions?", "Tuesdays 16:25"),
 ("History of science/Essay", "Essay topic: how Swiss clockmakers shared drawings. 2,300 words.", "What is my history of science essay about?", "How long does the history of science essay have to be?", "Swiss clockmakers"),
 ("History of science/Essay", "The essay counts for 60 percent.", "How much does the essay count?", "What part of the history grade is the essay?", "60 percent"),
 ("Signals/03 Sampling", "The recording was sampled at 22.7 kilohertz.", "At what rate was the recording in the sampling lecture sampled?", "What sampling rate did the lecture example use?", "22.7 kilohertz"),
 ("Signals/Project", "Project team: Joost, Amara and me; demo on 15 May.", "When is the signals project demo?", "Who is in my signals project team?", "15 May"),
], unanswered=[("When is the quantum mechanics exam?", "quantum"), ("What is the grade of my thesis?", "thesis"), ("Who teaches organic chemistry?", "chemistry"), ("When is the statistics homework due?", "statistics"), ("What is the topic of my robotics project?", "robotics"),
 ("Which book do we use in economics?", "economics"), ("How many credits is machine learning?", "machine learning"), ("Where is the fluid dynamics lab?", "fluid"), ("When does the semester end?", "semester"), ("What did we do in the acoustics lecture?", "acoustics")])

FLAT_FACTS = [
 ("Boiler pressure should read 1.7 bar.", "What pressure should the boiler show?", "How many bar does the boiler need?", "1.7 bar"),
 ("Locker at the pool: 118, code is the year of the fire.", "What is my locker number at the pool?", "Which locker do I have at the swimming pool?", "118"),
 ("Hedgehog rescue: ask for Benedikta, open until 19:30.", "Until when is the hedgehog rescue open?", "Who do I ask for at the hedgehog rescue?", "19:30"),
 ("Sewing machine needs needle size 80/12.", "Which needle does the sewing machine need?", "What needle size do I buy for sewing?", "80/12"),
 ("Hall light bulb is GU10, warm white.", "Which bulb goes in the hall light?", "What type of bulb is the hall light?", "GU10"),
 ("Sourdough starter is called Reginald, feed on Sundays.", "What is the sourdough starter called?", "When do I feed Reginald?", "Reginald"),
 ("Gate at the allotment closes at 21:15.", "When does the allotment gate close?", "How late can I leave the allotment?", "21:15"),
 ("Car tyres: 2.4 front, 2.9 rear when loaded.", "What tyre pressure do I use when the car is loaded?", "How much air goes in the rear tyres?", "2.9 rear"),
 ("Choir sings in E flat, second altos start.", "In which key does the choir sing?", "Who starts in the choir piece?", "E flat"),
 ("Ladder borrowed from Ottilie, bring back before the frost.", "Whose ladder do I have?", "When do I return the ladder?", "Ottilie"),
 ("Recycling glass only on odd weeks.", "When is glass collected?", "Which weeks can I put out the glass?", "odd weeks"),
 ("Spare fuse is behind the cookbook shelf.", "Where is the spare fuse?", "What is behind the cookbook shelf?", "behind the cookbook shelf"),
 ("Router reset: hold 14 seconds.", "How long do I hold the button to reset the router?", "How do I reset the router?", "14 seconds"),
 ("Bus 57 skips the hospital after 22:00.", "Does bus 57 stop at the hospital at night?", "Which bus skips the hospital?", "after 22:00"),
 ("Marathon number 6082, start block D.", "What is my marathon number?", "Which start block am I in?", "6082"),
 ("Wall plugs for the bathroom: 8 millimetres, grey.", "Which wall plugs do I need for the bathroom?", "What size are the bathroom plugs?", "8 millimetres"),
 ("Theo takes two sugars, Wanda none.", "How many sugars does Theo take?", "Who takes no sugar?", "two sugars"),
 ("Observatory evening moved to 6 March.", "When is the observatory evening?", "To what date did the observatory evening move?", "6 March"),
]
VAULTS["Loose notes"] = dict(flat=True, answered=[(f"IMG_{412 + 7 * i:04d}" if i % 3 == 0 else f"{20261100 + i}" if i % 3 == 1 else f"Untitled {i}", *fact) for i, fact in enumerate(FLAT_FACTS)] + [
 ("Untitled", "LONG The bicycle lock number is written inside the piano stool.", "Where did I write the bicycle lock number?", "What is written inside the piano stool?", "inside the piano stool"),
 ("export", "TABLE Shelf 214 | Walnut veneer | 77 sheets", "How many sheets of walnut veneer are there?", "On which shelf is the walnut veneer?", "77 sheets"),
], unanswered=[("What is the alarm code?", "alarm"), ("Where is the spare tent peg bag?", "tent"), ("When does the library close?", "library"), ("What size are the curtains?", "curtain"), ("Who has the snow shovel?", "shovel"),
 ("What is the gate code at the marina?", "marina"), ("Which paint did we use in the garage?", "garage"), ("What does Wanda's dog eat?", "wanda's dog"), ("When is the chess club?", "chess"), ("How tall is the bookcase?", "bookcase")])

VAULTS["Languages"] = dict(answered=[
 ("Deutsch/Heizung", "Die Heizkostenabrechnung betrug 612 Franken.", "How much was the heating bill?", "What did heating cost according to my German notes?", "612"),
 ("Deutsch/Heizung", "Der Heizungsmonteur heisst Ruedi Zgraggen.", "What is the name of the heating engineer?", "Who repairs the heating?", "Ruedi Zgraggen"),
 ("Deutsch/Garten", "Die Tomaten kommen am 19. Mai nach draussen.", "When do the tomatoes go outside?", "On which date do I plant out the tomatoes?", "19. Mai"),
 ("Deutsch/Garten", "Der Komposthaufen steht hinter dem Schuppen.", "Where is the compost heap?", "What is behind the shed?", "hinter dem Schuppen"),
 ("Deutsch/Wohnung", "Die Kündigungsfrist der Wohnung beträgt vier Monate.", "What is the notice period of the flat?", "How long before moving out do I give notice?", "vier Monate"),
 ("Deutsch/Wohnung", "Der Waschtag ist der Donnerstag.", "Which day is laundry day?", "When may I use the washing room?", "Donnerstag"),
 ("日本語/買い物", "洗濯機は八万四千円でした。", "洗濯機はいくらでしたか？", "How much was the washing machine in Japan?", "八万四千円"),
 ("日本語/買い物", "自転車は中村さんの店で買いました。", "自転車はどこで買いましたか？", "At whose shop did I buy the bicycle?", "中村さん"),
 ("日本語/旅行", "旅館の朝ごはんは七時十五分からです。", "旅館の朝ごはんは何時からですか？", "When does breakfast start at the ryokan?", "七時十五分"),
 ("日本語/旅行", "京都の部屋は竹の間です。", "京都の部屋の名前は何ですか？", "What is the name of the room in Kyoto?", "竹の間"),
 ("日本語/猫", "猫の名前はもなかです。", "猫の名前は何ですか？", "What is the cat called?", "もなか"),
 ("日本語/猫", "薬は一日に三回あげます。", "猫の薬は一日に何回ですか？", "How often does the cat get medicine?", "三回"),
 ("עברית/בית", "המפתח של המחסן אצל דליה.", "Who has the key to the storeroom?", "Where is the storeroom key?", "דליה"),
 ("עברית/בית", "הדוד נדלק בשעה 05:35.", "When does the water heater turn on?", "At what time does the boiler start?", "05:35"),
 ("עברית/משפחה", "יום ההולדת של סבתא ב-23 באוגוסט.", "When is grandmother's birthday?", "On which day in August is grandma's birthday?", "23 באוגוסט"),
 ("עברית/משפחה", "נועם אלרגי לשומשום.", "What is Noam allergic to?", "Who is allergic to sesame?", "שומשום"),
 ("Français/Voiture", "La vidange est prévue à 48 200 kilomètres.", "À combien de kilomètres est prévue la vidange ?", "When is the car's oil change due?", "48 200"),
 ("Français/Voiture", "Le garagiste s'appelle Monsieur Tavernier.", "Comment s'appelle le garagiste ?", "What is my mechanic called?", "Monsieur Tavernier"),
 ("Français/École", "La réunion des parents a lieu le 12 mars à 18 h 45.", "Quand a lieu la réunion des parents ?", "When is the parents' meeting?", "12 mars"),
 ("Français/École", "La maîtresse s'appelle Madame Okonjo.", "Comment s'appelle la maîtresse ?", "Who is the school teacher?", "Madame Okonjo"),
], unanswered=[("How much is the rent of the flat?", "miete"), ("電車は何時ですか？", "電車"), ("Who is my doctor in Tel Aviv?", "רופא"), ("Quel est le code de la porte ?", "code"), ("When do the potatoes go in the garden?", "kartoffel"),
 ("ホテルの電話番号は何ですか？", "電話"), ("When is Noam's school trip?", "טיול"), ("Combien coûte la cantine ?", "cantine"), ("Who waters the garden in summer?", "giess"), ("犬の名前は何ですか？", "犬")])

def twins(place, facts): return [(note, line, f"{a} at {place}?", f"In my {place} notes, {b[0].lower() + b[1:]}?", answer) for note, line, a, b, answer in facts]
VAULTS["Work"] = dict(answered=twins("work", [
 ("Shopping list", "Toner for the printer on floor 2.", "What do I have to buy", "What is on the shopping list", "Toner"), ("Shopping list", "Order from Bürobedarf Halm.", "Where do I order supplies", "Which shop do we order from", "Bürobedarf Halm"),
 ("Meeting notes", "Next meeting on 14 January in room Birch.", "When is the next meeting", "When do we meet next", "14 January"), ("Meeting notes", "Chaired by Rosalind.", "Who chairs the meeting", "Who leads the meeting", "Rosalind"),
 ("Contacts", "Building manager: Emre, extension 552.", "Who is the building manager", "What is the building manager's extension", "extension 552"), ("Ideas", "Try standing meetings on Mondays.", "What is my idea for meetings", "What do I want to try on Mondays", "standing meetings"),
 ("Plants", "The ficus gets water every 9 days.", "How often does the ficus get water", "When do I water the ficus", "9 days"), ("Goals", "Read one paper a week.", "What is my goal for reading", "How many papers do I want to read", "one paper a week"),
 ("Birthdays", "Cake for Anselm on 3 February.", "When is Anselm's birthday", "Who gets a cake in February", "3 February"), ("Keys", "Cabinet key is in the second drawer.", "Where is the cabinet key", "What is in the second drawer", "second drawer"),
 ("Lunch", "Canteen closes at 13:35.", "When does the canteen close", "How late can I have lunch", "13:35"), ("Printer", "Paper goes in tray 3.", "Which tray does the paper go in", "Where does the printer paper go", "tray 3"),
 ("Desk", "Desk height 108 centimetres.", "How high is my desk", "What height do I set the desk to", "108 centimetres"), ("Cleaning", "Whiteboards are wiped on Fridays.", "When are the whiteboards wiped", "What happens on Fridays", "Fridays"),
 ("Projects", "Project Heron ends in June.", "When does project Heron end", "Which project ends in June", "June"), ("Transport", "Shuttle leaves from gate 4.", "Where does the shuttle leave", "Which gate is the shuttle at", "gate 4"),
 ("Badges", "Lost badges cost 25 francs.", "What does a lost badge cost", "How much is a new badge", "25 francs"), ("Coffee", "Decaf is in the blue tin.", "Which tin has the decaf", "Where is the decaf", "blue tin"),
 ("Phones", "Reception is extension 500.", "What is the extension of reception", "How do I call reception", "extension 500"), ("Lights", "Lights go off at 20:45.", "When do the lights go off", "How late are the lights on", "20:45")]),
 unanswered=[("What eggs do I buy at work?", "eggs"), ("Who is the fire warden at work?", "warden"), ("Where is the first aid box at work?", "first aid"), ("What is the visitor code at work?", "visitor"), ("When is the audit at work?", "audit"),
 ("Who fixes the lift at work?", "lift"), ("Which day is home office at work?", "home office"), ("When is the team lunch at work?", "team lunch"), ("What is my locker at work?", "locker"), ("Who orders the flowers at work?", "flower")])
VAULTS["Home"] = dict(answered=twins("home", [
 ("Shopping list", "Eggs, oat milk and lamp oil.", "What do I have to buy", "What is on the shopping list", "Eggs, oat milk and lamp oil"), ("Shopping list", "Market stall of Mrs. Adeyemi.", "Where do I buy vegetables", "Which market stall do I go to", "Mrs. Adeyemi"),
 ("Meeting notes", "House meeting on 27 January in the cellar.", "When is the next meeting", "Where is the house meeting", "27 January"), ("Meeting notes", "Chaired by Leopold from the third floor.", "Who chairs the meeting", "Who leads the house meeting", "Leopold"),
 ("Contacts", "Building manager: Fatou, 079 555 01 46.", "Who is the building manager", "How do I reach the building manager", "Fatou"), ("Ideas", "Turn the balcony into a herb garden.", "What is my idea for the balcony", "What do I want to make of the balcony", "herb garden"),
 ("Plants", "The ficus gets water every 16 days.", "How often does the ficus get water", "When do I water the ficus", "16 days"), ("Goals", "Swim twice a week.", "What is my goal for sport", "How often do I want to swim", "twice a week"),
 ("Birthdays", "Cake for Philippa on 8 May.", "When is Philippa's birthday", "Who gets a cake in May", "8 May"), ("Keys", "Cabinet key hangs behind the clock.", "Where is the cabinet key", "What hangs behind the clock", "behind the clock"),
 ("Lunch", "Leftover soup is good until Thursday.", "How long is the soup good", "Until when can I eat the leftover soup", "until Thursday"), ("Printer", "Black ink is number 304.", "Which ink does the printer need", "What is the number of the black ink", "304"),
 ("Desk", "Desk height 71 centimetres.", "How high is my desk", "What height is the desk", "71 centimetres"), ("Cleaning", "Stairs are our turn in week 6.", "When is it our turn for the stairs", "Which week do we clean the stairs", "week 6"),
 ("Projects", "Bookshelf needs 12 brackets.", "How many brackets does the bookshelf need", "What does the bookshelf need", "12 brackets"), ("Transport", "Night tram stops at Lindenplatz.", "Where does the night tram stop", "Which stop is the night tram at", "Lindenplatz"),
 ("Heating", "Thermostat at 19.5 degrees.", "What is the thermostat set to", "How warm do we heat", "19.5 degrees"), ("Coffee", "Grinder on setting 11.", "What is the grinder setting", "How fine do I grind the coffee", "setting 11"),
 ("Phones", "The landline ends in 73.", "What does the landline end in", "What are the last digits of the landline", "73"), ("Lights", "Porch lamp comes on at 17:05.", "When does the porch lamp come on", "What time is the porch lamp set to", "17:05")]),
 unanswered=[("Which toner do I buy at home?", "toner"), ("Who is the electrician at home?", "electrician"), ("What is the door code at home?", "door code"), ("When is the chimney sweep at home?", "chimney"), ("Where is the ironing board at home?", "ironing"),
 ("Who has the spare key at home?", "spare key"), ("Which day is paper collected at home?", "paper collected"), ("What is the size of the rug at home?", "rug"), ("When do guests arrive at home?", "guest"), ("Which bin is for metal at home?", "metal")])

SUBJECTS = "harbour,meadow,violin,glacier,orchard,lantern,compass,quarry,archive,mosaic,ferry,saddle,barometer,loom,pebble,cellar,turbine,falcon,thicket,anvil".split(",")
ACTIONS = "sketched,measured,compared,sorted,listed,described,photographed,visited,repaired,counted".split(",")
DETAILS = "in poor light,for the second time,without much success,before the rain,with a borrowed ruler,from memory,on the way back,at the edge of town,over several days,after a long talk".split(",")
def filler(chance, sentences):
    return " ".join(f"The {chance.choice(SUBJECTS)} was {chance.choice(ACTIONS)} {chance.choice(DETAILS)}." for _ in range(sentences))

def note_text(name, lines, vault, chance):
    properties, body = [], []
    for line in filter(None, lines):
        if line.startswith("PROPS "): properties += line[6:].split("; ")
        elif line.startswith("LONG "): body += [filler(chance, 1500), line[5:], filler(chance, 1500)]  # The fact is in the middle of about 250,000 characters.
        elif line.startswith("TABLE "):
            rows = [f"Shelf {number} | {chance.choice(SUBJECTS)} | {number % 40 + 100} sheets" for number in range(1, 3001)]
            rows[213] = line[6:]
            body.append("Place | Material | Amount\n---|---|---\n" + "\n".join(rows))
        else: body.append(line)
    heading = "" if vault.get("flat") else f"# {vault.get('heading') or name.rsplit('/', 1)[-1]}\n\n"
    head = "---\n" + "\n".join(properties) + "\n---\n" if properties else ""
    return head + heading + "\n\n".join(body or [filler(chance, 3)]) + "\n"

def write_vault(folder, vault, note_count, seed):
    chance = random.Random(seed)
    lines = {}
    for note, line, *_ in vault["answered"]: lines.setdefault(note, []).append(line)
    top_folders = sorted({note.split("/")[0] for note in lines if "/" in note}) or [""]
    number, day = 0, date(2025, 1, 6)
    while len(lines) < note_count:
        number += 1
        if vault.get("same_dates"): name = str(day + timedelta(days=number))
        elif vault.get("flat"): name = f"Untitled {100 + number}"
        else: name = "/".join(filter(None, [chance.choice(top_folders), f"{chance.choice(SUBJECTS).title()} {number}"]))
        lines.setdefault(name, [filler(chance, chance.randint(2, 12))])
    texts = {}
    for position, name in enumerate(sorted(lines)):
        texts[name] = note_text(name, lines[name], vault, chance)
        path = folder / f"{name}.md"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(texts[name], encoding="utf-8")
        # An imported journal has one file date; other vaults have a day each. Written dates never lie in the future.
        stamp = 1_797_000_000 if vault.get("same_dates") else 1_780_000_000 + position % 180 * 86_400
        os.utime(path, (stamp, stamp))
    return texts

def problems(name, vault, texts):
    found = []
    if len(vault["answered"]) < 20 or len(vault["unanswered"]) < 10: found.append(f"{name}: {len(vault['answered'])} answered, {len(vault['unanswered'])} unanswered")
    everything = "\n".join(f"{note}\n{text}" for note, text in texts.items()).lower()
    for note, _, first, _, answer in vault["answered"]:
        if answer not in texts[note]: found.append(f"{name}: “{answer}” is not in {note} ({first})")
        holders = [other for other, text in texts.items() if answer in text]
        if len(answer) > 4 and holders != [note]: found.append(f"{name}: “{answer}” is in {holders}")
    found += [f"{name}: “{word}” is in the vault, yet “{question}” has no answer" for question, word in vault["unanswered"] if word.lower() in everything]
    return found

def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--unrelated", type=int, default=0)
    options = parser.parse_args()
    if options.folder.exists() and any(options.folder.iterdir()): sys.exit(f"{options.folder} is not empty; name a new folder.")
    vaults = dict(VAULTS)
    if options.unrelated: vaults["Recipes in a crowd"] = dict(VAULTS["Recipes"], crowd=options.unrelated)
    rows, found = [], []
    for name, vault in vaults.items():
        texts = write_vault(options.folder / name, vault, len({fact[0] for fact in vault["answered"]}) + vault["crowd"] if "crowd" in vault else 50, seed=name)
        found += problems(name, vault, texts)
        for number, (note, _, first, second, answer) in enumerate(vault["answered"], 1): rows.append([name, f"A{number:02d}", "answered", first, second, answer, f"{note}.md"])
        for number, (question, _) in enumerate(vault["unanswered"], 1): rows.append([name, f"U{number:02d}", "not in the notes", question, "", "(nothing from the notes)", ""])
        for number, (question, answer) in enumerate(vault.get("over_many", []), 1): rows.append([name, f"M{number:02d}", "over many notes", question, "", answer, ""])
        print(f"{name}: {len(texts)} notes, {len(vault['answered'])} answered and {len(vault['unanswered'])} unanswered questions")
    with open(options.folder / "questions.csv", "w", newline="", encoding="utf-8-sig") as sheet:
        writer = csv.writer(sheet)
        writer.writerow(["vault", "id", "kind", "wording 1", "wording 2", "expected answer", "expected note", "asked in", "found by its text", "answered from its text", "result", "what Siri said"])
        writer.writerows(rows)
    if found: sys.exit("\n".join(["Problems:"] + found))
    print(f"{len(rows)} questions in questions.csv; every answer is in its note only, and no unanswered question has one.")

if __name__ == "__main__": main()
