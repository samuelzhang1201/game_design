# The open revolt and the deposition: C0-34 and C0-35

Status: written, not built (#1233). The text is final, and the game does not load this file: every entry of `chapter_0_events.md` has its event, and these have none until the war of the revolt can be fought and says how it ended (#1232). Whoever builds them moves the entries there, and their Chinese, at the end of this file, to `game_story/zh/chapter_0/chapter_0_events.md`; the Chinese answers go to `locale/`. Then this file is deleted. The Chinese face lacks two of their characters (漉, 黜) and is rebuilt with them (`tools/words/build_chinese_font.py`).

Where the beats stand in the chapter: `docs/design/PROLOGUE_ACTS.md` §5.1. Three pages of C0-40 are here as well, for the ways a revolt can end. Every figure is a first guess (*tune*).

---

### C0-34 · Open Revolt — `chapter · template`
**Trigger:** the Duke's party reaches open revolt, nobody has found the plot out (C0-32 never played), Lady Corina is still in the party, and the king is at court. **Scene:** You remember the hunt, and a cup that Lady Corina had warmed for you herself. The ceiling is not one of yours. It is Ashvale's, and somebody has painted summer clouds on it. Your brother sits beside the bed. He has been there since yesterday, he says, because somebody had to be. You have been taken ill. The physician has written down what it is. On the table there is one candle, and a paper in which you resign the crown to your brother, with real affection. The date has been filled in. Only your own name is wanting. He lays the pen where you can reach it, and after a moment he moves it a little nearer. You are to take your time, he says. The lords have been told noon.
**Choices:** ① Give me the pen. Opens C0-35S. The game is lost. ② Get out of bed, and walk to the door. `revolt_fled`; legitimacy −4 (the king came home in a carter's coat); Hale +6 (he had waited two nights behind the stables with a second horse); the rebels have three days' start. ③ Ask him what he means to do with it. Only where Tomas thinks well enough of the king (10 or more). `tomas_let_go`; legitimacy −1; the faction's commitment −10 (the duke had the king in his house, and opened the gate); no start for the rebels.

### C0-34A · Open Revolt — `chapter · template`
**Trigger:** as C0-34, but the king is with his army. **Scene:** The rider has changed horses eleven times, and his shirt not once. He will not say it in front of the others, so you walk with him as far as the picket line. Ashvale has raised its banner. Your brother has been cried at the market crosses as Keeper of the Realm, the king being unwell. There was a coach for you, the rider says, with blinds, and a physician. When you did not come to the hunt they sent the physician home, and read out his paper without you. That was five days ago. It took them that long to agree on who should tell you. He looks you up and down with some care. He would like to be able to say, he says, that he has seen you on your feet.
**Choices:** ① Let the whole army see me on my feet. Legitimacy +3; unrest +2 (now everybody has heard of it). ② Not a word, until I know who is with him. The king learns which houses are out; legitimacy −2 (the camp had it from the cooks by supper). ③ Give him a clean shirt, and an answer for my brother. Tomas +6; the faction's commitment −5; legitimacy −1.

### C0-34K · Open Revolt — `chapter · template`
**Trigger:** the Duke's party reaches open revolt, and the king had named the plot to Tomas (`conspiracy_named`). It comes before every other opening. **Scene:** A parcel has come from Ashvale, addressed in your brother's hand. There is no letter in it. There is a pen. It has been cut, and it has never been dipped. You have read the paper that it was meant for. The rest comes by road, and is here by noon. Ashvale's banner is up, the gate is shut, and the men on the wall have been told that they are guarding the realm. For want of anything else to do, the council passes the pen round the table. It is a very good one, says the Steward. Nobody likes to be the one who puts it down. When it comes back to you, it is warm.
**Choices:** ① Call out the houses, and sign it with this. Legitimacy +3; 400 gold for the couriers; the faction's commitment +5. ② Send it back to him. Tomas +4; the faction's commitment −5; legitimacy −1. ③ Break it. Marshal +4; Tomas −8; legitimacy +1.

### C0-34O · Open Revolt — `chapter · template`
**Trigger:** the Duke's party reaches open revolt on any other path, the forced revolt from month 33 among them. **Scene:** Your brother is not at the table this morning. He sent word last night, very properly, that he would be kept at home. Captain Hale has brought in what was nailed to the market cross, and the nail as well. The king is unwell, it says, and has been for some time. Those who love him will understand it if his brother takes the weight from him until he is mended. It is dated tomorrow. There is one like it in every market town along the road, and under some of them men are already falling in. Hale has been through it twice, and each time he looked up from it at you. You have read it standing, with a piece of bread in your other hand. He would like to know what he should say that you have got.
**Choices:** ① Let them come and look at me. Legitimacy +3; 300 gold (the doors stood open for a week, and so did the kitchens). ② Have every one of them pulled down. Unrest −2; legitimacy −2 (everybody went to see what had been there). ③ Nail one of mine up beside it. Legitimacy +1; the faction's commitment −5 (his own towns could read both).

### C0-34M · The Marshal's Brother — `chapter · template`
**Trigger:** the same council, behind the opening: Ser Brandt is Marshal and is not in the Duke's party, and Lord Edgar is. **Scene:** Ser Brandt has laid his baton on the oak and stepped back from it. Harrow is out with your brother, and Harrow is his brother. Edgar has written to him. It is four lines long, and he has never been known to write more. He is sorry about it, he writes, and Brandt had better know that the left of their line is weak. The Marshal has been up all night with that. Either it is true, he says, and then Edgar is a better man than he ever let anybody see. Or it is not. He would know which, if it were any other lord. He does not think that you should be served by a man who has to wonder.
**Choices:** ① Pick it up, Brandt. `marshal_kept`; Marshal +15; legitimacy −2 (one Harrow on each side of the field). ② Captain Hale will carry it. `marshal_stood_down`; Hale is Marshal; Marshal −5; Hale +8; legitimacy +2. ③ Write back to him. Edgar's commitment −20; Edgar +6; Marshal −8 (he wrote it, and did not read it over); legitimacy −1.

### C0-34B · The Password — `chapter · template`
**Trigger:** the same council, in place of C0-34M: Ser Brandt is Marshal, and is in the Duke's party himself, whether Lord Edgar is or not. **Scene:** Ser Brandt set the watch himself last night, as he does every night. Then he walked out through it and took the Harrow road. The sentry saluted him. Harrow is out with your brother, and he has gone to lead its men. He has left his baton on the table, and under it a sheet of paper. It has the new password on it, and the name of the sergeant who drinks. There is a gap behind the smithy, it says, wide enough for two men side by side, and he has been meaning to have it closed. He would be obliged if you would see to that before he comes back. He does not say why he has gone. He supposes that you know. Captain Hale has been down to look, and the gap is there. He has put two men in it. It would have been easier, he says, if there had been nothing.
**Choices:** ① The baton is yours, Captain. Hale is Marshal; Hale +8; legitimacy +1. ② Leave it where it is. He may want it again. The crown has no Marshal; Brandt +10; his commitment −15; legitimacy −2. ③ Strike his name off, in front of the men. `brandt_struck`; Brandt −15; his commitment +10; Hale −4; legitimacy +3.

### C0-34Q · The Queen's List — `chapter · template`
**Trigger:** the same council, behind that: the Queen is in the Duke's party. Not where the king has bought her away from it (`queen_husband`, `queen_secret`). **Scene:** The Queen left before it was light, by the road to her family's lands, and she has left everything in order. There is a list on the table in her own neat hand. It has two columns: what she brought with her when she was married, and what she found here. The first has gone with her. The second is all in its place. The Steward, who is her cousin, has been going from room to room with it since breakfast, hoping to find a mistake. It is right to the last spoon. The Weighhouse is out with your brother. It has gone into the matter, and it finds him the better risk. The last line of the list is you. It runs across both columns, and she has not said to which of them you belong. Where the figure ought to be there is only a small dot, where the pen has rested.
**Choices:** ① Write and ask her which column. `queen_column`; the Queen +12; her commitment −20; legitimacy −2 (the king wrote to a rebel house before he had answered it). ② Sign it as correct, and send it after her. `queen_signed`; the Queen −4; legitimacy +2. ③ Put my seal on her family's house across the square. `queen_sealed`; 3,000 gold; the Queen −15; her commitment +10; the Steward −8.

### C0-34D · The Sword in the Cloth — `chapter · template`
**Trigger:** the same council, behind that: Princess Nora has gone over (`nora_defected`). **Scene:** Nobody wants to be the one to say it, so Captain Hale does. Your daughter has the right of your brother's line. He saw her from the hill, and knew her before he could see her face. She had the front rank standing to, and she was walking along it, looking at their boots. He taught her that, he says. The sword that she left behind has been in the armoury since, in the same cloth. She has some other man's now, and it is too long for her. He has brought hers up with him. He lays it on the table and does not say what it is for, because he does not know. It only seemed wrong to him that nobody had mentioned it.
**Choices:** ① Send it to her. `nora_sword_sent`; Nora +10; her commitment −15; legitimacy −3 (the king armed a rebel). ② It stays here until she comes for it. Nora +3; Hale +3. ③ Have it broken, and see that she hears. Nora −25; her commitment +10; Hale −8; legitimacy +3.

### C0-34N · The Vanguard — `chapter · template`
**Trigger:** the same council, in place of C0-34D: Princess Nora is at court. **Scene:** Princess Nora does not sit down. She has worked out where her uncle will have to cross, and on which day, and has drawn it for you on the back of somebody's petition. The Steward turns it over, to see whose. It is a good drawing. She wants the vanguard, and she asks for it so quietly that the whole table hears. He gave her her first pony, she says, as if one of you had asked. It bit. Then she says that there is one more thing, and that she would sooner it were settled here than on the day. If somebody has to take him, she would like to know now who it is to be.
**Choices:** ① You will. The vanguard is yours. `nora_vanguard`; Nora +12; Marshal −4; legitimacy −1. ② Somebody else. You stay by me. Nora −10; legitimacy +2 (the heir was kept out of it). ③ I will. He is my brother. The king rides to the army; Nora +4; legitimacy +3.

### C0-34S · The Son — `chapter · template`
**Trigger:** a month after the opening, the war not over, and the king still holds Aymer (`held=char_aymer`); Lord Edgar is in the Duke's party, and Harrow is not the only house in arms (`rebel_houses>=2`). It comes before C0-34T, which then waits for the next month. The host has not moved until now, and it sets out whatever is answered. **Scene:** Lord Edgar has come for the boy himself. He stands in the yard with a led horse, saddled, and a fur cloak over his arm, and he does not look at either of them. The cloak is your brother's. Aymer is to have it whether he comes or not, because the rooms on that side of your house were always cold. Edgar has learned the rest by heart, and he says it to the horse. Your brother wants his son back. For him you may have Harrow: the land, the men, and Edgar, who would go home tonight and not come out again. That last part was his own idea, he says. He has cattle to see to. Up in the room with the good chimney the chess has stopped. Aymer does not call down. When you look again there is only the guard at the window, with a chessman in his hand.
**Choices:** ① Put him on the horse. Aymer is let go, and goes to his father; House Harrow goes home, with its land and its men, and Lord Edgar leaves the party, and so does Ser Brandt if he is in it; Tomas +10; Aymer +10; Nora +8. ② Give him the cloak. He stays. He is held still; Aymer −10; Tomas −10; Nora −8; the faction's commitment +10.

### C0-34SH · The Son — `chapter · template`
**Trigger:** as C0-34S, where Lord Edgar is not in the party and more than one house is in arms (`rebel_houses>=2`). The house that is offered is the one whose most committed member is the least committed of all. **Scene:** An old servant of your brother's has come for the boy. He stands in the yard with a led horse, saddled, and a fur cloak over his arm. The cloak is your brother's. Aymer is to have it whether he comes or not, the old man says, because the rooms on that side of your house were always cold. There is a letter as well. Your brother wants his son back, and he will pay for him with a house: its land, and every man that it has sent him. He gives you the name of it. It is not the one that he would miss the most, he writes, and he would sooner tell you so than have you find it out. Up in the room with the good chimney the chess has stopped. Aymer does not call down. When you look again there is only the guard at the window, with a chessman in his hand.
**Choices:** ① Put him on the horse. Aymer is let go, and goes to his father; that house goes home, with its land and its men, and its members leave the party; Tomas +10; Aymer +10; Nora +8. ② Give him the cloak. He stays. He is held still; Aymer −10; Tomas −10; Nora −8; the faction's commitment +10.

### C0-34SG · The Son — `chapter · template`
**Trigger:** as C0-34S, where only one house is in arms (`!rebel_houses>=2`), and Tomas cannot spare it. **Scene:** An old servant of your brother's has come for the boy. He stands in the yard with a led horse, saddled, and a fur cloak over his arm. The cloak is your brother's. Aymer is to have it whether he comes or not, the old man says, because the rooms on that side of your house were always cold. There is a letter as well. Your brother wants his son back. He cannot pay for him in men, he writes, because he has only the one house, and without it he would be sitting in a field by himself. So he has sold his silver. It came to two thousand, and it is in the saddlebags. He would be obliged if you counted it, because he had to do it in a hurry. Up in the room with the good chimney the chess has stopped. Aymer does not call down. When you look again there is only the guard at the window, with a chessman in his hand.
**Choices:** ① Put him on the horse. Aymer is let go, and goes to his father; 2,000 gold; Tomas +10; Aymer +10; Nora +8. ② Give him the cloak. He stays. He is held still; Aymer −10; Tomas −10; Nora −8; the faction's commitment +10.

### C0-34T · Under a White Cloth — `chapter · template`
**Trigger:** a month after the opening, the war not over, and truce days and inviolable envoys both decreed (`truce_days`, `envoys`). **Scene:** It is your own law that a man who comes under a white cloth is not to be touched, and your brother has come to see whether you meant it. He has brought one servant, a folding table and two stools. They have set it up in the wet grass, where both armies can see it. He has thought of a candle as well, but there is a wind. He tries it three times, and then he puts it back in his pocket. He had thought that it would be quicker, he says. He has a book with him, with the names of the men on his side who will not be going home. He wonders whether you keep one. What he would like to know is what it would cost to stop.
**Choices:** ① Go home, all of you. Nobody will be asked where he was. `revolt_terms`; the war is over; Tomas leaves the court; Corina and Edgar +10; contentment +2; legitimacy −6. Arc 1 *marginalized*. ② Half of it, then. Sit down. `tomas_regent`; the war is over; Tomas +25; Nora −15; legitimacy −12. Arc 1 *conceded*. ③ Take your table away. The war goes on; the faction's commitment +10; legitimacy +2.

### C0-34V · A Pair of Boots — `chapter · template`
**Trigger:** the war is won. **Scene:** They found your brother in a barn, sitting on a sack, with his boots off. It was the boots, he says, not the war. Nobody has tied his hands, because nobody cared to be the one to ask him for them. The council got up when he came in, and now it does not know how to sit down again. He looks about for a chair, and there is none free but yours. He would like it written down that the lords came because he asked them, and that their men came because they were told to. The Steward writes it down. After that he does not say anything clever. He stands there in his stockings and asks where his son is.
**Choices:** ① In the morning, on the block. `tomas_executed`; he dies; Aymer −40; Corina and Edgar −15; Nora −5; unrest −4; contentment −2; legitimacy +5. ② A cell. He may have his boots. He is held (`hold`); he leaves the court; Aymer −10; legitimacy +3. ③ A horse, and the road over the border. `tomas_exiled`; he leaves the court; Tomas +10; Aymer +8; Nora −4; legitimacy −3. Whatever the answer: `revolt_won`, `arc1_crushed`, and the faction is over.

### C0-34VA · A Pair of Boots — `chapter · template`
**Trigger:** as C0-34V, where the king holds Aymer (`held=char_aymer`). **Scene:** They found your brother in a barn, sitting on a sack, with his boots off. It was the boots, he says, not the war. Nobody has tied his hands, because nobody cared to be the one to ask him for them. The council got up when he came in, and now it does not know how to sit down again. He would like it written down that the lords came because he asked them, and that their men came because they were told to. The Steward writes it down. Then he stands there in his stockings and asks where his son is, and you send for him. Aymer comes down with the guard behind him, and stops inside the door. Your brother asks him whether he has been warm enough. He says that he has. He looks at his father's feet. Then he sits down on the floor, in front of the whole council, and pulls off his own boots, and holds them out. They are much too small. Your brother takes them, and stands there with one in each hand.
**Choices:** as C0-34V, and Aymer is no longer held.

### C0-34QA · The Last Line — `chapter · template`
**Trigger:** the same council, behind the end by victory (C0-34V, C0-34VA) or by terms (C0-34T ① and ②), and before C0-34VN: the Queen went over (C0-34Q), and the king wrote to ask which column (`queen_column`). It holds as well where her house came home before the end. **Scene:** The Queen comes in by the side door, with the list under her arm. She lays it in front of you, open at the last line, and turns it round so that you can read it. The dot is still there. Your letter is pinned beside it, the one in which you asked her which column. She did not answer it, she says, because it was a poor question. She ought to have ruled a third. One does not leave a space in an account, she says. She has gone through a whole war with it, and it has annoyed her every day. She has brought her own pen. She would like to know what she is to put.
**Choices:** ① Leave it empty, and stay. `queen_home`; she comes back to court; the Queen +25; the Steward +6; legitimacy −4. ② Take it home with you. `queen_away`; she stays with her family; the Queen −8; legitimacy +2. ③ What it cost. You will answer for it. Not after terms. `queen_tried`; she is held (`hold`); 4,000 gold from her house; the Queen −30; the Steward −12; legitimacy +4.

### C0-34QS · The Last Line — `chapter · template`
**Trigger:** as C0-34QA, where the king signed the list (`queen_signed`). **Scene:** The Queen comes in by the side door, with the list under her arm. She lays it in front of you, open at the last line, and turns it round so that you can read it. The dot is still there. Beneath it is your name, where you signed the whole as correct. It was not, she says. There was a line in it without a figure, and it was your own, and you put your name under it. Nobody in her family has ever signed a thing that he had not read to the end. One does not leave a space in an account, she says. She has gone through a whole war with it, and it has annoyed her every day. She has brought her own pen. She would like to know what she is to put.
**Choices:** ① Leave it empty, and stay. `queen_home`; she comes back to court; the Queen +25; the Steward +6; legitimacy −4. ② Take it home with you. `queen_away`; she stays with her family; the Queen −8; legitimacy +2. ③ What it cost. You will answer for it. Not after terms. `queen_tried`; she is held (`hold`); 4,000 gold from her house; the Queen −30; the Steward −12; legitimacy +4.

### C0-34QH · The Last Line — `chapter · template`
**Trigger:** as C0-34QA, where the king sealed her family's house (`queen_sealed`). **Scene:** The Queen comes in by the side door, with the list under her arm. She lays it in front of you, open at the last line, and turns it round so that you can read it. The dot is still there. There is a new one above it, in fresh ink: one house across the square, with wax on the door. She has put it in the column of what she brought with her, she says, and she has made a note that it was not she who mislaid it. One does not leave a space in an account, she says. She has gone through a whole war with it, and it has annoyed her every day. She has brought her own pen. She would like to know what she is to put.
**Choices:** ① Leave it empty, and stay. `queen_home`; she comes back to court; the Queen +25; the Steward +6; legitimacy −4; the seal comes off the house. ② Take it home with you. `queen_away`; she stays with her family; the Queen −8; legitimacy +2. ③ What it cost. You will answer for it. Not after terms. `queen_tried`; she is held (`hold`); 4,000 gold from her house; the Queen −30; the Steward −12; legitimacy +4.

### C0-34BM · The Gap Behind the Smithy — `chapter · template`
**Trigger:** the same council, behind the end by victory (C0-34V, C0-34VA) or by terms (C0-34T ① and ②), and before C0-34VN: Ser Brandt went over (C0-34B), and the crown has another Marshal. It holds as well where Harrow came home before the end. **Scene:** Ser Brandt has walked up from the gate by himself, without a sword. The sentry was the same one, and he saluted him again. He does not say that he is sorry. He asks whether the gap behind the smithy has been closed. It has, Captain Hale says. With stone? With stone. The baton is under somebody else's arm now, and he looks at it only once. It has been polished, he says. He never did that. Then he has nothing more to ask. He stands there with his hands behind his back and waits to be told where to go.
**Choices:** ① Nobody has set the watch tonight. See to it. `brandt_home`; he comes back to court, without an office; Brandt +20; Hale +5; legitimacy −4. ② Go home to Harrow. `brandt_away`; he stays away from the court; Brandt −5; legitimacy +1. ③ You took an oath. You will answer for it. Not after terms. `brandt_tried`; he is held (`hold`); Brandt −30; Hale −12; Edgar −12; legitimacy +4.

### C0-34BL · The Gap Behind the Smithy — `chapter · template`
**Trigger:** as C0-34BM, where the crown has no Marshal. **Scene:** Ser Brandt has walked up from the gate by himself, without a sword. The sentry was the same one, and he saluted him again. He does not say that he is sorry. He asks whether the gap behind the smithy has been closed. It has, Captain Hale says. With stone? With stone. The baton is on the table, where he left it. It has lain there for the whole of the war, and the servants have dusted round it. He looks at it for some time, and nobody helps him. Then he has nothing more to ask. He stands there with his hands behind his back and waits to be told where to go.
**Choices:** ① Nobody has set the watch tonight. See to it. `brandt_home`; he comes back to court, and is Marshal again; Brandt +20; Hale +5; legitimacy −4. ② Go home to Harrow. `brandt_away`; he stays away from the court; Brandt −5; legitimacy +1. ③ You took an oath. You will answer for it. Not after terms. `brandt_tried`; he is held (`hold`); Brandt −30; Hale −12; Edgar −12; legitimacy +4.

### C0-34BX · The Gap Behind the Smithy — `chapter · template`
**Trigger:** as C0-34BM, where the king had struck off his name (`brandt_struck`), whoever is Marshal. **Scene:** Ser Brandt has walked up from the gate by himself, without a sword. The sentry was the same one, and he saluted him again. The clerk could not find him on the roll, so he has put him down as a visitor, and Brandt has the slip of paper in his hand. He does not say that he is sorry. He asks whether the gap behind the smithy has been closed. It has, Captain Hale says. With stone? With stone. He does not look at the baton. Then he has nothing more to ask. He holds on to his slip, and waits to be told where to go.
**Choices:** ① Nobody has set the watch tonight. See to it. `brandt_home`; he comes back to court, and his name goes back on the roll; without an office; Brandt +20; Hale +5; legitimacy −4. ② Go home to Harrow. `brandt_away`; he stays away from the court; Brandt −5; legitimacy +1. ③ You took an oath. You will answer for it. Not after terms. `brandt_tried`; he is held (`hold`); Brandt −30; Hale −12; Edgar −12; legitimacy +4.

### C0-34VN · Nora Comes In — `chapter · template`
**Trigger:** the same council, behind C0-34V or behind the terms of C0-34T: Nora had gone over (`nora_defected`). **Scene:** Your daughter has come in by herself, on foot, leading her horse. There is a cut over one of her eyes, and somebody has sewn it badly. She gave her sword to the first sentry that she met. He did not know what to do with it, and he is standing behind her in the doorway, still holding it out. You let me wait, she says. She has had a whole war in which to think of something longer. Captain Hale looks at the wall. She does not ask what will become of her uncle, or of her. There is a gate to the churchyard on the north side, where her mother is, and she would like to know whether she may still use it.
**Choices:** ① I ought to have told you. `nora_home`; she comes back to court; Nora +35; Hale +6; legitimacy −4. ② You may. And you will live near it. `nora_housed`; she stays away from the court; Nora +8; legitimacy +1. ③ You will answer for it, like the others. Not after terms, where nobody is to be asked. `nora_tried`; she is held; Nora −30; Hale −15; legitimacy +5.

### C0-35 · Deposition — `chapter · template`
**Trigger:** the war is lost. Never before month 25, and never without the petition and the obstruction before it. **Scene:** They do it in your own council room, because the table is there. The lords come in by twos, and find something to look at. Nobody is rude to you. Your brother waits beside the chair until it is empty, and you discover that the only way to empty it is to get up. Everybody else is standing too. It is not clear for which of you. He has picked out a house for you himself, he says, low, so that it stays between the two of you. It has a garden. Then he sits down. He puts his hands on the arms of it, one and then the other, as if it might be hot. For a moment he looks round the table for somebody to ask.
**Choices:** ① Leave by the door you came in by. The game is lost.

### C0-35N · Deposition — `chapter · template`
**Trigger:** as C0-35, where Nora had gone over (`nora_defected`). **Scene:** They do it in your own council room, because the table is there. The lords come in by twos, and find something to look at. Nobody is rude to you. Your brother waits beside the chair until it is empty, and you discover that the only way to empty it is to get up. He has picked out a house for you himself, he says. It has a garden. Then he sits down, and tells your daughter that it will be hers one day, as he promised. She is at the window, with her back to the room. She has just seen how it is done. When you come to the door she is there before you, and she holds it open. It is a heavy door. She does not say anything, and she does not let go of it until you are through.
**Choices:** ① Go through it. The game is lost.

### C0-35S · Deposition — `chapter · template`
**Trigger:** the same council, behind C0-34 ①: the king signed. **Scene:** It is a good pen, and it takes no time at all. Your brother blots the paper for you, and reads it through to see whether you have spelled him right. Then there is nothing left for him to do with his hands. It is nearly noon, and he puts out the candle. You are looking better already, he says. There is to be a house for you, with a garden, and he will come on Sundays. You can see that he means to. The coach is at the door, with its blinds down. On the stairs the lords get to their feet for you, one after another, out of habit. Then they remember, and sit down again.
**Choices:** ① Put on the warm cloak. The game is lost.

### C0-40TV · The Chapter's Close — `chapter · template`
**Trigger:** the second page of the close: crushed, the revolt won (`revolt_won`). **Scene:** The second sheet is your brother's, and most of it is other people. She has the men who went out for him, and the men who went out for you, and she has put them in one column, by their villages, because that is how the letters will have to go. Where it comes to him she has written down what you decided, in the words that you used. She has not added any of her own. It is the longest sheet in the roll, she says. She would be obliged if nobody ever asked her to cast it up.
**Choices:** one answer, which changes nothing, as on every page of the close.

### C0-40TP · The Chapter's Close — `chapter · template`
**Trigger:** the same: marginalized, by the terms of C0-34T ① (`revolt_terms`). **Scene:** The second sheet is your brother's, and it ends at a folding table in a wet field. Everybody was to go home, and nobody was to be asked where he had been. She has kept to that, she says. There is a gap in the dues from their halls, some weeks long, and under the reason for it she has written *weather*. It is the only thing in the whole roll that is not true, and she would like you to know that she knows it.
**Choices:** one answer, which changes nothing, as on every page of the close.

### C0-40TO · The Chapter's Close — `chapter · template`
**Trigger:** the same: unsettled, the revolt still being fought when the last month came. **Scene:** The second sheet is your brother's, and she has stopped in the middle of it, because the war has not. She can give you what it has cost as far as last Friday. After that the messengers come too often for the ink to dry. She has thought about what to write at the top, she says. If it goes one way it will be a rebellion, and if it goes the other it will be the first year of a reign. She has left room for either.
**Choices:** one answer, which changes nothing, as on every page of the close.

---

# In Chinese

### C0-34 · 公开叛乱 — `chapter · template`
**Scene:** 你记得那场狩猎，也记得 Corina 夫人亲手替你温过一杯酒。头顶的天花板不是你家的。是 Ashvale 的，上面有人画了夏天的云。你兄长坐在床边。他从昨天起就在这儿了，他说，总得有个人在。你病倒了。得的是什么病，医生已经写了下来。桌上点着一支蜡烛，放着一份文书，说你满怀手足之情，把王位让给你兄长。日期已经填好，只差你自己的名字。他把笔放在你够得着的地方，过了一会儿，又往近处挪了挪。慢慢来，他说。他跟各位勋爵说的是正午。
**Choices:** ① 把笔给我。 ② 下床，朝门口走。 ③ 问他打算拿王冠做什么。

### C0-34A · 公开叛乱 — `chapter · template`
**Scene:** 信使一路换了十一匹马，衬衣一次也没换过。当着别人的面他不肯说，你就陪他走到拴马桩那边。Ashvale 竖起了旗。你兄长已经在各处市集的十字架下被宣告为王国的守护人，因为国王病了。本来有一辆马车等着你，信使说，车窗挂着帘子，还有一位医生。你没有去打猎，他们就把医生打发回家，你不在，文书也照样念了。那是五天前的事。该派谁来告诉你，他们商量了这么久。他仔细地把你从头看到脚。他说，他希望回去以后能说，他亲眼见过你站着。
**Choices:** ① 让全军都看看我站着的样子。 ② 先别声张，等我弄清谁跟了他。 ③ 给他一件干净衬衣，再替我带句话给我兄长。

### C0-34K · 公开叛乱 — `chapter · template`
**Scene:** Ashvale 送来一个包裹，上面是你兄长的字。里面没有信，只有一支笔。笔尖削好了，从没蘸过墨。它原本要签的那份文书，你读过。其余的消息走大路来，中午就到了：Ashvale 竖起了旗，大门关着，墙上的人听说自己是在保卫王国。议会一时想不出还能做什么，就把那支笔绕着桌子传了一圈。总管说，是支很好的笔。谁也不愿意由自己把它放下。传回你手里的时候，它是温的。
**Choices:** ① 召集各家出兵，就用这支笔签。 ② 给他送回去。 ③ 折断它。

### C0-34O · 公开叛乱 — `chapter · template`
**Scene:** 今天早上你兄长没有来开会。昨天夜里他派人来说过，礼数很周全，说家里有事走不开。Hale 队长带来了钉在市集十字架上的告示，连钉子一起带来了。上面说，国王病了，已经病了一阵子；凡是爱戴他的人，都会明白，在他痊愈之前，由他兄长替他挑起这副担子。落款是明天。沿路每个集镇都有一张，有几处，告示底下已经在列队了。Hale 看了两遍，每一遍都从纸上抬起头来看你。你是站着读完的，另一只手里还拿着一块面包。他想知道，别人问起来，他该说你得的是什么病。
**Choices:** ① 让他们自己来看我。 ② 一张不留，全撕下来。 ③ 在旁边钉一张我的。

### C0-34M · 元帅的兄弟 — `chapter · template`
**Scene:** Brandt 爵士把权杖放在橡木桌上，往后退了一步。Harrow 家跟着你兄长反了，而 Harrow 家是他哥哥的。Edgar 给他写了信，四行，谁也没见他写过更长的。他为这件事抱歉，信上说，另外 Brandt 最好知道，他们那边左翼很弱。元帅为这句话一夜没睡。要么是真的，他说，那 Edgar 就比他肯让人看见的要好。要么不是。换了别的勋爵，他一眼就能分得出来。他觉得，你不该用一个心里没底的人。
**Choices:** ① 拿起来，Brandt。 ② 让 Hale 队长来拿。 ③ 给他回信。

### C0-34B · 口令 — `chapter · template`
**Scene:** 昨天夜里，Brandt 爵士照例亲自布了岗。然后他从岗哨中间走出去，上了往 Harrow 的路。哨兵还向他敬了礼。Harrow 家跟着你兄长反了，他去带他们的兵。他把权杖留在桌上，底下压着一张纸。纸上写着新的口令，还有那个爱喝酒的军士叫什么名字。铁匠铺后面有一处缺口，上面说，够两个人并排走过，他一直想叫人堵上。他请你在他回来之前把这件事办了。他没有写自己为什么走。他想，你是知道的。Hale 队长下去看过，缺口确实在那儿。他派了两个人守着。他说，要是那儿什么也没有，倒还好受些。
**Choices:** ① 权杖归你了，队长。 ② 就放在那儿。他也许还用得着。 ③ 当着士兵的面，把他除名。

### C0-34Q · 王后的单子 — `chapter · template`
**Scene:** 天还没亮，王后就走了，走的是回她娘家领地的那条路。走之前，她把样样东西都料理清楚了。桌上有一张单子，是她自己工整的笔迹，分成两栏：她出嫁时带来的，和她来时这里就有的。第一栏跟着她走了。第二栏一件不少，都在原处。总管是她的表亲，吃过早饭就拿着单子，一间屋子一间屋子地对，盼着能找出一处错来。连勺子都对得上。Weighhouse 家跟了你兄长。他们仔细算过，觉得押在他身上更稳当。单子的最后一行是你。这一行横跨两栏，她没有说你该算在哪一边。该填数目的地方只有一个小墨点，是笔尖停过的地方。
**Choices:** ① 写信问她，我算哪一栏。 ② 签字认可，给她送去。 ③ 把广场对面她娘家的宅子封了。

### C0-34D · 布里的剑 — `chapter · template`
**Scene:** 谁也不想由自己来说，于是 Hale 队长说了。你女儿领着你兄长的右翼。他是从山坡上看见她的，还看不清脸就认出来了。她让头一排站好，自己沿着队伍走过去，挨个看他们的靴子。那是他教她的，他说。她留下的那把剑，后来一直放在军械库里，还裹着那块布。她现在用的是别人的，对她来说太长了。他把她那把带来了。他把剑放在桌上，没有说带来做什么，因为他自己也不知道。他只是觉得，一直没有人提起它，这样不对。
**Choices:** ① 给她送去。 ② 放在这儿，等她自己来拿。 ③ 折断它，再让她知道。

### C0-34N · 前锋 — `chapter · template`
**Scene:** Nora 公主没有坐下。她算出了她伯父会从哪里过河，在哪一天，画了张图给你，画在不知谁的请愿书背面。总管把它翻过来，看看是谁的。图画得很好。她要带前锋，说得很轻，全桌的人都听见了。她的第一匹小马是他送的，她说，倒像是你们哪位问过似的。那马咬人。然后她说，还有一件事，她宁可在这里说定，也不想到了那天再说。要是总得有个人去抓他，她想现在就知道是谁。
**Choices:** ① 你去。前锋归你。 ② 别人去。你跟着我。 ③ 我去。他是我兄长。

### C0-34S · 儿子 — `chapter · template`
**Scene:** Edgar 勋爵亲自来接那孩子。他站在院子里，牵着一匹备好鞍的空马，胳膊上搭着一件毛皮斗篷，两样他都不看。斗篷是你兄长的。Aymer 走不走，斗篷都归他，因为你家那一侧的屋子向来就冷。其余的话 Edgar 是背下来的，他对着马说。你兄长要儿子回去。拿 Harrow 家来换：地、兵，还有 Edgar 自己，他今晚就回家，再也不出来。最后这一条是他自己的主意，他说。家里还有牛要照看。楼上，烟囱最好的那间屋子里，棋停了。Aymer 没有朝下面喊。你再抬头看，窗口只剩下那个卫兵，手里捏着一枚棋子。
**Choices:** ① 扶他上马。 ② 斗篷给他。人留下。

### C0-34SH · 儿子 — `chapter · template`
**Scene:** 来接那孩子的是你兄长家的一个老仆人。他站在院子里，牵着一匹备好鞍的空马，胳膊上搭着一件毛皮斗篷。斗篷是你兄长的。Aymer 走不走，斗篷都归他，老人说，因为你家那一侧的屋子向来就冷。还有一封信。你兄长要儿子回去，愿意拿一个家族来换：那一家的地，还有那一家派给他的每一个人。是哪一家，他写明了。这不是他最舍不得的那一家，他写道，他宁可自己告诉你，也不想等你发现。楼上，烟囱最好的那间屋子里，棋停了。Aymer 没有朝下面喊。你再抬头看，窗口只剩下那个卫兵，手里捏着一枚棋子。
**Choices:** ① 扶他上马。 ② 斗篷给他。人留下。

### C0-34SG · 儿子 — `chapter · template`
**Scene:** 来接那孩子的是你兄长家的一个老仆人。他站在院子里，牵着一匹备好鞍的空马，胳膊上搭着一件毛皮斗篷。斗篷是你兄长的。Aymer 走不走，斗篷都归他，老人说，因为你家那一侧的屋子向来就冷。还有一封信。你兄长要儿子回去。他拿不出人来换，他写道，因为跟着他的只有一家，没了这一家，他就得一个人坐在野地里。所以他把家里的银器卖了，卖了两千，就在鞍袋里。请你点一点，他数的时候很匆忙。楼上，烟囱最好的那间屋子里，棋停了。Aymer 没有朝下面喊。你再抬头看，窗口只剩下那个卫兵，手里捏着一枚棋子。
**Choices:** ① 扶他上马。 ② 斗篷给他。人留下。

### C0-34T · 白布之下 — `chapter · template`
**Scene:** 打着白布来的人不可伤害，这是你自己立的法，你兄长来看看你是不是当真。他带了一个仆人、一张折叠桌和两只凳子，摆在湿漉漉的草地上，两边的军队都看得见。他还想到了带蜡烛，可是有风。他点了三次，就把它收回了口袋。他说，他原以为会快一些。他随身带着一个本子，上面记着他那边再也回不了家的人的名字。他想知道你有没有也记一本。他还想知道，要停下来，得付什么价钱。
**Choices:** ① 都回家去吧。谁去过哪里，没有人会问。 ② 那就分你一半。坐吧。 ③ 把你的桌子搬走。

### C0-34V · 一双靴子 — `chapter · template`
**Scene:** 他们在一间谷仓里找到了你兄长，他坐在一只麻袋上，靴子脱了。是靴子的缘故，他说，不是打仗的缘故。没有人绑他的手，因为谁也不愿意去开口叫他伸出来。他进来的时候，议会全站了起来，现在不知道该怎么坐回去。他四下里找椅子，空着的只有你那一把。他说，他希望能记上一笔：勋爵们来，是因为他开了口；他们的人来，是因为接了命令。总管记下了。这以后，他再没说什么聪明话。他穿着袜子站在那儿，问他的儿子在哪里。
**Choices:** ① 明天早上，斩首。 ② 关起来。靴子可以给他。 ③ 给他一匹马，让他出境。

### C0-34VA · 一双靴子 — `chapter · template`
**Scene:** 他们在一间谷仓里找到了你兄长，他坐在一只麻袋上，靴子脱了。是靴子的缘故，他说，不是打仗的缘故。没有人绑他的手，因为谁也不愿意去开口叫他伸出来。他进来的时候，议会全站了起来，现在不知道该怎么坐回去。他说，他希望能记上一笔：勋爵们来，是因为他开了口；他们的人来，是因为接了命令。总管记下了。然后他穿着袜子站在那儿，问他的儿子在哪里，你就叫人去带。Aymer 下来了，卫兵跟在后面，他进了门就站住。你兄长问他，这些日子穿得够不够暖。他说够。他看着父亲的脚。然后他当着整个议会的面坐到地上，把自己的靴子脱下来，递了过去。靴子小得多。你兄长接了，就那么站着，一只手里拿一只。
**Choices:** ① 明天早上，斩首。 ② 关起来。靴子可以给他。 ③ 给他一匹马，让他出境。

### C0-34QA · 最后一行 — `chapter · template`
**Scene:** 王后从侧门进来，腋下夹着那张单子。她把它摊在你面前，翻到最后一行，又转过来，好让你看清楚。那个墨点还在。旁边别着你的信，就是问她你算哪一栏的那封。她没有回信，她说，因为问得不好。她当初就该画出第三栏来。账上是不能留空的，她说。她带着这个空走完了整整一场仗，它没有一天不叫她心烦。笔她自己带来了。她想知道，这里该写什么。
**Choices:** ① 空着吧。你留下。 ② 带回你娘家去。 ③ 写这场仗的花费。你要为它受审。

### C0-34QS · 最后一行 — `chapter · template`
**Scene:** 王后从侧门进来，腋下夹着那张单子。她把它摊在你面前，翻到最后一行，又转过来，好让你看清楚。那个墨点还在。底下是你的名字，整张单子你都签字认可了。其实不对，她说。里面有一行没有数目，还是你自己的那一行，你就把名字签在了它下面。她家里从来没有人签过一样没有读到底的东西。账上是不能留空的，她说。她带着这个空走完了整整一场仗，它没有一天不叫她心烦。笔她自己带来了。她想知道，这里该写什么。
**Choices:** ① 空着吧。你留下。 ② 带回你娘家去。 ③ 写这场仗的花费。你要为它受审。

### C0-34QH · 最后一行 — `chapter · template`
**Scene:** 王后从侧门进来，腋下夹着那张单子。她把它摊在你面前，翻到最后一行，又转过来，好让你看清楚。那个墨点还在。它上面添了新的一行，墨色还很新：广场对面宅子一座，门上有封蜡。她把它记在自己带来的那一栏，她说，还注明了，弄丢它的不是她。账上是不能留空的，她说。她带着这个空走完了整整一场仗，它没有一天不叫她心烦。笔她自己带来了。她想知道，这里该写什么。
**Choices:** ① 空着吧。你留下。 ② 带回你娘家去。 ③ 写这场仗的花费。你要为它受审。

### C0-34BM · 铁匠铺后面的缺口 — `chapter · template`
**Scene:** Brandt 爵士是一个人从城门走上来的，没有佩剑。还是那个哨兵，又向他敬了礼。他没有说抱歉。他问，铁匠铺后面的缺口堵上了没有。堵上了，Hale 队长说。用石头？用石头。权杖如今夹在别人的胳膊底下，他只看了一眼。擦亮过了，他说。他从来不擦。这以后，他没有别的要问了。他背着手站在那儿，等人告诉他该去哪里。
**Choices:** ① 今晚还没有人布岗。你去办。 ② 回 Harrow 去吧。 ③ 你宣过誓。你要为它受审。

### C0-34BL · 铁匠铺后面的缺口 — `chapter · template`
**Scene:** Brandt 爵士是一个人从城门走上来的，没有佩剑。还是那个哨兵，又向他敬了礼。他没有说抱歉。他问，铁匠铺后面的缺口堵上了没有。堵上了，Hale 队长说。用石头？用石头。权杖还在桌上，在他放下的地方。它在那儿躺了整整一场仗，仆人们擦桌子都绕着它。他看了好一会儿，没有人替他解围。这以后，他没有别的要问了。他背着手站在那儿，等人告诉他该去哪里。
**Choices:** ① 今晚还没有人布岗。你去办。 ② 回 Harrow 去吧。 ③ 你宣过誓。你要为它受审。

### C0-34BX · 铁匠铺后面的缺口 — `chapter · template`
**Scene:** Brandt 爵士是一个人从城门走上来的，没有佩剑。还是那个哨兵，又向他敬了礼。书记官在名册上找不到他，就把他登记成了访客，那张条子还捏在他手里。他没有说抱歉。他问，铁匠铺后面的缺口堵上了没有。堵上了，Hale 队长说。用石头？用石头。他没有去看权杖。这以后，他没有别的要问了。他捏着那张条子，等人告诉他该去哪里。
**Choices:** ① 今晚还没有人布岗。你去办。 ② 回 Harrow 去吧。 ③ 你宣过誓。你要为它受审。

### C0-34VN · Nora 回来 — `chapter · template`
**Scene:** 你女儿是一个人回来的，牵着马，走着来的。她一边眉骨上有道口子，有人替她缝过，缝得很糟。她把剑交给了碰见的第一个哨兵。那人不知道该拿它怎么办，这会儿正站在她身后的门口，两手还捧着。你让我等，她说。她有整整一场仗的工夫，可以想出一句更长的话来。Hale 队长看着墙。她没有问她伯父会怎么样，也没有问自己会怎么样。墓园北边有一扇门，她母亲葬在那里。她想知道，那扇门她还能不能走。
**Choices:** ① 我早该告诉你的。 ② 能走。你就在附近住下吧。 ③ 你和别人一样，要为这件事受审。

### C0-35 · 废黜 — `chapter · template`
**Scene:** 事情就在你自己的议事厅里办，因为桌子在那儿。勋爵们两个两个地进来，各自找样东西看着。没有人对你无礼。你兄长站在椅子旁边，等它空出来；你这才发现，要让它空出来，只有自己站起身这一个办法。其他人也都站着。说不清是为你们哪一个站的。他亲自替你挑了一处房子，他说，声音压得很低，只有你们两个听得见。那儿有个园子。然后他坐了下去。他把手放上扶手，先放一只，再放另一只，好像怕它烫。有那么一会儿，他沿着桌子看了一圈，想找个人问问。
**Choices:** ① 从进来的那扇门出去。

### C0-35N · 废黜 — `chapter · template`
**Scene:** 事情就在你自己的议事厅里办，因为桌子在那儿。勋爵们两个两个地进来，各自找样东西看着。没有人对你无礼。你兄长站在椅子旁边，等它空出来；你这才发现，要让它空出来，只有自己站起身这一个办法。他亲自替你挑了一处房子，他说。那儿有个园子。然后他坐了下去，对你女儿说，照他答应过的，有朝一日这把椅子归她。她站在窗边，背对着屋子。这把椅子是怎么换人的，她刚刚看过。你走到门口，她已经在那儿了，替你把门拉开。那是一扇很重的门。她什么也没说，也没有松手，一直到你走出去。
**Choices:** ① 走出去。

### C0-35S · 废黜 — `chapter · template`
**Scene:** 是支好笔，一会儿就签完了。你兄长替你把墨吸干，从头读了一遍，看你有没有写错他的名字。这以后，他的两只手就没有事可做了。快到正午，他把蜡烛灭了。你的气色已经好多了，他说。会有一处房子给你，带园子，他每个星期天都来。你看得出来，他是真的打算来。马车停在门口，帘子放着。楼梯上，勋爵们一个接一个地为你站起来，是出于习惯。然后他们想起来了，又坐了下去。
**Choices:** ① 披上那件厚斗篷。

### C0-40TV · 章终 — `chapter · template`
**Scene:** 第二张是你兄长的，写的却大半是别人。替他出去打仗的人，替你出去打仗的人，她都有；她把他们写在同一栏里，按村子排，因为信也只能照这样去送。写到他的地方，她记的是你的决定，用的是你的原话，自己一个字也没有添。这是整卷里最长的一张，她说。要是永远没有人叫她把这一栏加出个总数来，她会很感激。

### C0-40TP · 章终 — `chapter · template`
**Scene:** 第二张是你兄长的，写到湿草地上的一张折叠桌为止。人人都可以回家，谁去过哪里，没有人会问。她照办了，她说。他们各家该交的钱粮断了几个星期，在缘由那一栏，她写的是“天气”。整卷里只有这一处不是实话，她希望你知道，她自己心里有数。

### C0-40TO · 章终 — `chapter · template`
**Scene:** 第二张是你兄长的，她写到一半停住了，因为仗还没有停。花了多少，她可以报到上个星期五。再往后，信使来得太勤，墨都来不及干。抬头该写什么，她想过了，她说。要是往一边走，这就是一场叛乱；要是往另一边走，这就是新朝的第一年。她给两种都留了地方。
