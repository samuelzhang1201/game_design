# C0-34 Open Revolt and C0-35 Deposition: draft

Draft for #1233. Not in the game. Every figure is a first guess (*tune*).

## Order

1. **The revolt opens**, one of four: C0-34 (nobody found the plot out, the king is at court), C0-34A (the same, the king is with the army), C0-34K (he had named the plot to Tomas, `conspiracy_named`), C0-34O (every other way, among them the forced one from month 33).
2. **Behind it, in the same council**: C0-34M where Ser Brandt is Marshal and Lord Edgar is out with Tomas; then C0-34D where Nora has gone over, or C0-34N where she is at court.
3. **The war is played on the map.** A month later, with truce days and inviolable envoys decreed, C0-34T: terms.
4. **The end**: won, C0-34V; where Nora had gone over, C0-34VN behind it, and behind terms too; lost, C0-35 or C0-35N; signed away in the first scene, C0-35S.
5. **The chapter's close** has a page of its own for each: C0-40TV won, C0-40TP terms, C0-40TO not over by month 36.

## Scenes

### C0-34 · Open Revolt
You remember the hunt, and a cup that Lady Corina had warmed for you herself. The ceiling is not one of yours. It is Ashvale's, and somebody has painted summer clouds on it. Your brother sits beside the bed. He has been there since yesterday, he says, because somebody had to be. You have been taken ill. The physician has written down what it is. On the table there is one candle, and a paper in which you resign the crown to your brother, with real affection. The date has been filled in. Only your own name is wanting. He lays the pen where you can reach it, and after a moment he moves it a little nearer. You are to take your time, he says. The lords have been told noon.
1. **Give me the pen.** Opens C0-35S. The game is lost.
2. **Get out of bed, and walk to the door.** `revolt_fled`; legitimacy −4 (the king came home in a carter's coat); Hale +6 (he had waited two nights behind the stables with a second horse); the rebels have three days' start.
3. **Ask him what he means to do with it.** Only where Tomas thinks well enough of the king (10 or more). `tomas_let_go`; legitimacy −1; the faction's commitment −10 (the duke had the king in his house, and opened the gate); no start for the rebels.

### C0-34A · Open Revolt
The rider has changed horses eleven times, and his shirt not once. He will not say it in front of the others, so you walk with him as far as the picket line. Ashvale has raised its banner. Your brother has been cried at the market crosses as Keeper of the Realm, the king being unwell. There was a coach for you, the rider says, with blinds, and a physician. When you did not come to the hunt they sent the physician home, and read out his paper without you. That was five days ago. It took them that long to agree on who should tell you. He looks you up and down with some care. He would like to be able to say, he says, that he has seen you on your feet.
1. **Let the whole army see me on my feet.** Legitimacy +3; unrest +2 (now everybody has heard of it).
2. **Not a word, until I know who is with him.** The king learns which houses are out; legitimacy −2 (the camp had it from the cooks by supper).
3. **Give him a clean shirt, and an answer for my brother.** Tomas +6; the faction's commitment −5; legitimacy −1.

### C0-34K · Open Revolt
A parcel has come from Ashvale, addressed in your brother's hand. There is no letter in it. There is a pen. It has been cut, and it has never been dipped. You have read the paper that it was meant for. The rest comes by road, and is here by noon. Ashvale's banner is up, the gate is shut, and the men on the wall have been told that they are guarding the realm. For want of anything else to do, the council passes the pen round the table. It is a very good one, says the Steward. Nobody likes to be the one who puts it down. When it comes back to you, it is warm.
1. **Call out the houses, and sign it with this.** Legitimacy +3; 400 gold for the couriers; the faction's commitment +5.
2. **Send it back to him.** Tomas +4; the faction's commitment −5; legitimacy −1.
3. **Break it.** Marshal +4; Tomas −8; legitimacy +1.

### C0-34O · Open Revolt
Your brother is not at the table this morning. He sent word last night, very properly, that he would be kept at home. Captain Hale has brought in what was nailed to the market cross, and the nail as well. The king is unwell, it says, and has been for some time. Those who love him will understand it if his brother takes the weight from him until he is mended. It is dated tomorrow. There is one like it in every market town along the road, and under some of them men are already falling in. Hale has been through it twice, and each time he looked up from it at you. You have read it standing, with a piece of bread in your other hand. He would like to know what he should say that you have got.
1. **Let them come and look at me.** Legitimacy +3; 300 gold (the doors stood open for a week, and so did the kitchens).
2. **Have every one of them pulled down.** Unrest −2; legitimacy −2 (everybody went to see what had been there).
3. **Nail one of mine up beside it.** Legitimacy +1; the faction's commitment −5 (his own towns could read both).

### C0-34M · The Marshal's Brother
Ser Brandt has laid his baton on the oak and stepped back from it. Harrow is out with your brother, and Harrow is his brother. Edgar has written to him. It is four lines long, and he has never been known to write more. He is sorry about it, he writes, and Brandt had better know that the left of their line is weak. The Marshal has been up all night with that. Either it is true, he says, and then Edgar is a better man than he ever let anybody see. Or it is not. He would know which, if it were any other lord. He does not think that you should be served by a man who has to wonder.
1. **Pick it up, Brandt.** `marshal_kept`; Marshal +15; legitimacy −2 (one Harrow on each side of the field).
2. **Captain Hale will carry it.** `marshal_stood_down`; Hale is Marshal; Marshal −5; Hale +8; legitimacy +2.
3. **Write back to him.** Edgar's commitment −20; Edgar +6; Marshal −8 (he wrote it, and did not read it over); legitimacy −1.

### C0-34D · The Sword in the Cloth
Nobody wants to be the one to say it, so Captain Hale does. Your daughter has the right of your brother's line. He saw her from the hill, and knew her before he could see her face. She had the front rank standing to, and she was walking along it, looking at their boots. He taught her that, he says. The sword that she left behind has been in the armoury since, in the same cloth. She has some other man's now, and it is too long for her. He has brought hers up with him. He lays it on the table and does not say what it is for, because he does not know. It only seemed wrong to him that nobody had mentioned it.
1. **Send it to her.** `nora_sword_sent`; Nora +10; her commitment −15; legitimacy −3 (the king armed a rebel).
2. **It stays here until she comes for it.** Nora +3; Hale +3.
3. **Have it broken, and see that she hears.** Nora −25; her commitment +10; Hale −8; legitimacy +3.

### C0-34N · The Vanguard
Princess Nora does not sit down. She has worked out where her uncle will have to cross, and on which day, and has drawn it for you on the back of somebody's petition. The Steward turns it over, to see whose. It is a good drawing. She wants the vanguard, and she asks for it so quietly that the whole table hears. He gave her her first pony, she says, as if one of you had asked. It bit. Then she says that there is one more thing, and that she would sooner it were settled here than on the day. If somebody has to take him, she would like to know now who it is to be.
1. **You will. The vanguard is yours.** `nora_vanguard`; Nora +12; Marshal −4; legitimacy −1.
2. **Somebody else. You stay by me.** Nora −10; legitimacy +2 (the heir was kept out of it).
3. **I will. He is my brother.** The king rides to the army; Nora +4; legitimacy +3.

### C0-34T · Under a White Cloth
It is your own law that a man who comes under a white cloth is not to be touched, and your brother has come to see whether you meant it. He has brought one servant, a folding table and two stools. They have set it up in the wet grass, where both armies can see it. He has thought of a candle as well, but there is a wind. He tries it three times, and then he puts it back in his pocket. He had thought that it would be quicker, he says. He has a book with him, with the names of the men on his side who will not be going home. He wonders whether you keep one. What he would like to know is what it would cost to stop.
1. **Go home, all of you. Nobody will be asked where he was.** `revolt_terms`; the war is over; Tomas leaves the court; Corina and Edgar +10; contentment +2; legitimacy −6. Arc 1 *marginalized*.
2. **Half of it, then. Sit down.** `tomas_regent`; the war is over; Tomas +25; Nora −15; legitimacy −12. Arc 1 *conceded*.
3. **Take your table away.** The war goes on; the faction's commitment +10; legitimacy +2.

### C0-34V · A Pair of Boots
They found your brother in a barn, sitting on a sack, with his boots off. It was the boots, he says, not the war. Nobody has tied his hands, because nobody cared to be the one to ask him for them. The council got up when he came in, and now it does not know how to sit down again. He looks about for a chair, and there is none free but yours. He would like it written down that the lords came because he asked them, and that their men came because they were told to. The Steward writes it down. After that he does not say anything clever. He stands there in his stockings and asks where his son is.
1. **In the morning, on the block.** `tomas_executed`; he dies; Aymer −40; Corina and Edgar −15; Nora −5; unrest −4; contentment −2; legitimacy +5.
2. **A cell. He may have his boots.** `tomas_held`; he leaves the court; Aymer −10; legitimacy +3.
3. **A horse, and the road over the border.** `tomas_exiled`; he leaves the court; Tomas +10; Aymer +8; Nora −4; legitimacy −3.

Whatever the answer: `revolt_won`, `arc1_crushed`, and the faction is over.

### C0-34VN · Nora Comes In
Your daughter has come in by herself, on foot, leading her horse. There is a cut over one of her eyes, and somebody has sewn it badly. She gave her sword to the first sentry that she met. He did not know what to do with it, and he is standing behind her in the doorway, still holding it out. You let me wait, she says. She has had a whole war in which to think of something longer. Captain Hale looks at the wall. She does not ask what will become of her uncle, or of her. There is a gate to the churchyard on the north side, where her mother is, and she would like to know whether she may still use it.
1. **I ought to have told you.** `nora_home`; she comes back to court; Nora +35; Hale +6; legitimacy −4.
2. **You may. And you will live near it.** `nora_housed`; she stays away from the court; Nora +8; legitimacy +1.
3. **You will answer for it, like the others.** Not after terms, where nobody is to be asked. `nora_tried`; she is held; Nora −30; Hale −15; legitimacy +5.

### C0-35 · Deposition
They do it in your own council room, because the table is there. The lords come in by twos, and find something to look at. Nobody is rude to you. Your brother waits beside the chair until it is empty, and you discover that the only way to empty it is to get up. Everybody else is standing too. It is not clear for which of you. He has picked out a house for you himself, he says, low, so that it stays between the two of you. It has a garden. Then he sits down. He puts his hands on the arms of it, one and then the other, as if it might be hot. For a moment he looks round the table for somebody to ask.
1. **Leave by the door you came in by.** The game is lost.

### C0-35N · Deposition
They do it in your own council room, because the table is there. The lords come in by twos, and find something to look at. Nobody is rude to you. Your brother waits beside the chair until it is empty, and you discover that the only way to empty it is to get up. He has picked out a house for you himself, he says. It has a garden. Then he sits down, and tells your daughter that it will be hers one day, as he promised. She is at the window, with her back to the room. She has just seen how it is done. When you come to the door she is there before you, and she holds it open. It is a heavy door. She does not say anything, and she does not let go of it until you are through.
1. **Go through it.** The game is lost.

### C0-35S · Deposition
It is a good pen, and it takes no time at all. Your brother blots the paper for you, and reads it through to see whether you have spelled him right. Then there is nothing left for him to do with his hands. It is nearly noon, and he puts out the candle. You are looking better already, he says. There is to be a house for you, with a garden, and he will come on Sundays. You can see that he means to. The coach is at the door, with its blinds down. On the stairs the lords get to their feet for you, one after another, out of habit. Then they remember, and sit down again.
1. **Put on the warm cloak.** The game is lost.

### C0-40TV · The Chapter's Close (the revolt won)
The second sheet is your brother's, and most of it is other people. She has the men who went out for him, and the men who went out for you, and she has put them in one column, by their villages, because that is how the letters will have to go. Where it comes to him she has written down what you decided, in the words that you used. She has not added any of her own. It is the longest sheet in the roll, she says. She would be obliged if nobody ever asked her to cast it up.

### C0-40TP · The Chapter's Close (terms)
The second sheet is your brother's, and it ends at a folding table in a wet field. Everybody was to go home, and nobody was to be asked where he had been. She has kept to that, she says. There is a gap in the dues from their halls, some weeks long, and under the reason for it she has written *weather*. It is the only thing in the whole roll that is not true, and she would like you to know that she knows it.

### C0-40TO · The Chapter's Close (not over)
The second sheet is your brother's, and she has stopped in the middle of it, because the war has not. She can give you what it has cost as far as last Friday. After that the messengers come too often for the ink to dry. She has thought about what to write at the top, she says. If it goes one way it will be a rebellion, and if it goes the other it will be the first year of a reign. She has left room for either.
