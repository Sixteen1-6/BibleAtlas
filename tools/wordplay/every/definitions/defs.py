import json, os
MB="sacred-texts.com's transcription, in the copy at github.com/jonnyg23/mahabrain (commit b00aa50)"
EL="StudyLight's transcription, in the MyBible module at github.com/batanus/bible-resources (commit 14a8b1a)"
FO="the UniqueBible.app module of the 1898 text, at github.com/darrelwright/UniqueBible_Books (commit 4017a67)"
EA="CCEL's text of the dictionary, in the Bible Dictionary Dataset at github.com/neuu-org/bible-dictionary-dataset (commit b8e82aa)"
BH='https://biblehub.com/commentaries/'
T='2026-12-22'
def c(src,on,page,q,read=MB,at=None): return {'source':src,'quote':q,'on':on,'at':at or f'on {on}','url':BH+page+'.htm','read':read,'retrieved':T}
def b(q,at,n): return {'source':'bullinger-fos','quote':q,'at':f'{at}, p. {n}','url':f'https://archive.org/details/figuresofspeechu00bull/page/{n}/mode/1up','read':FO,'retrieved':T}
D={
'two-ends-meaning-everything':c('keil-delitzsch','Isaiah 37:28','kad/isaiah/37','Sitting down and rising up ... going out and coming in ... denote every kind of human activity.'),
'picture-line-then-a-plain-line':c('keil-delitzsch','Proverbs 11:22','kad/proverbs/11','an emblematical proverb in which the first and second lines are related to each other as figure and its import'),
'numbers':c('jfb','Job 5:19','jfb/job/5','The Hebrew idiom fixes on a certain number (here "six"), in order to call attention as to a thing of importance; then increases the force by adding, with a "yea, nay seven," the next higher number'),
'proud-brought-low-the-lowly-lifted-up':c('barnes','Luke 14:11','barnes/luke/14',"it is a part of God's regular plan to abase the proud, to bring down the lofty, to raise up those that be bowed down"),
'judgment-matches-the-deed':c('barnes','Isaiah 34:10','barnes/isaiah/34','God usually directs his punishment of individuals and of nations in the line of their offences, and thus his judgments become commonly a recompence in kind.'),
'funeral-song':{'source':'easton','quote':'an elegy or dirge. The first example of this form of poetry is the lament of David over Saul and Jonathan ... Prophecy sometimes took the form of a lament when it predicted calamity','at':'the entry "Lamentation"','url':'https://biblehub.com/topical/l/lamentation.htm','read':EA,'retrieved':T},
'mocking-song-over-a-fallen-tyrant':c('barnes','Isaiah 14:4','barnes/isaiah/14','a satire, or a song of triumph over enemies ... a taunting speech, a song of triumph over the prostrate king of Babylon'),
'god-takes-his-people-to-court':c('clarke','Hosea 4:1','clarke/hosea/4','what we should call a lawsuit, in which God is plaintiff, and the Israelites defendants. It is Jehovah versus Israel and Judah. But when has God a controversy with any land? - Answer. When there is no truth, nor mercy, nor knowledge of God in the land.'),
'hymn-inside-a-letter':c('ellicott','1 Timothy 4:9','ellicott/1_timothy/4','some great truth which, in the Church of the first days, had already obtained among the congregations a broad, if not a universal currency, as one of the great watchwords of the faith. Now we find one of these taken apparently from a Christian hymn, now from one of the public prayers or thanksgivings.',EL),
'common-cause':b('The figure is an appeal to the feelings or opinions of others, which they have in common with ourselves, and to which we submit the matter.','Anacœnosis; or, Common Cause',968),
'exchange-of-parts-of-speech':b('It means that one part of speech is used instead of another:-as a noun for a verb or a verb for a noun, etc.','Antimereia: or, Exchange of Parts of Speech',491),
'exchange-of-cases':b('The figure is so called, because one case is put instead of another case. ... in Antiptosis the governing noun becomes the adjective','Antiptosis; or, Exchange of Cases',507),
'exchange-of-accidence':b('Exchange of one Voice, Mood, Tense, Person, Number, Degree, or Gender, for another','Heterosis; or, Exchange of Accidence',510),
'exchange':b('Enallage is a figure of grammar; and consists of an exchange of words, or a substitution of one word for another.','Enallage; or, Exchange',490),
}
json.dump(D,open(os.path.dirname(os.path.abspath(__file__))+'/defs.json','w'),ensure_ascii=False,indent=1)
