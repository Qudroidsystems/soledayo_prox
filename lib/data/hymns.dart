import 'models.dart';

/// Hymns put into a new library, so the church can start straight away.
///
/// Only songs whose words are in the public domain everywhere (authors who died long ago) are here.
/// Modern worship songs need a licence (e.g. CCLI) — the church types or imports those itself.
class BuiltInHymns {
  BuiltInHymns._();

  static const _pd = 'Public domain';

  static List<Song> get all => [
        Song(title: 'Amazing Grace', author: 'John Newton', year: '1779', copyright: _pd, sections: Song.parseLyrics(_amazingGrace)),
        Song(title: 'Blessed Assurance', author: 'Fanny Crosby', year: '1873', copyright: _pd, sections: Song.parseLyrics(_blessedAssurance)),
        Song(title: 'Holy, Holy, Holy', author: 'Reginald Heber', year: '1826', copyright: _pd, sections: Song.parseLyrics(_holyHolyHoly)),
        Song(title: 'It Is Well With My Soul', author: 'Horatio Spafford', year: '1873', copyright: _pd, sections: Song.parseLyrics(_itIsWell)),
        Song(title: 'Rock of Ages', author: 'Augustus Toplady', year: '1776', copyright: _pd, sections: Song.parseLyrics(_rockOfAges)),
        Song(title: 'What a Friend We Have in Jesus', author: 'Joseph Scriven', year: '1855', copyright: _pd, sections: Song.parseLyrics(_whatAFriend)),
      ];

  static const _amazingGrace = '''
[Verse 1]
Amazing grace! How sweet the sound
That saved a wretch like me!
I once was lost, but now am found;
Was blind, but now I see.

[Verse 2]
'Twas grace that taught my heart to fear,
And grace my fears relieved;
How precious did that grace appear
The hour I first believed.

[Verse 3]
Through many dangers, toils and snares,
I have already come;
'Tis grace hath brought me safe thus far,
And grace will lead me home.

[Verse 4]
The Lord has promised good to me,
His word my hope secures;
He will my shield and portion be
As long as life endures.

[Verse 5]
When we've been there ten thousand years,
Bright shining as the sun,
We've no less days to sing God's praise
Than when we'd first begun.
''';

  static const _blessedAssurance = '''
[Verse 1]
Blessed assurance, Jesus is mine!
O what a foretaste of glory divine!
Heir of salvation, purchase of God,
Born of His Spirit, washed in His blood.

[Chorus]
This is my story, this is my song,
Praising my Saviour all the day long;
This is my story, this is my song,
Praising my Saviour all the day long.

[Verse 2]
Perfect submission, perfect delight,
Visions of rapture now burst on my sight;
Angels descending bring from above
Echoes of mercy, whispers of love.

[Verse 3]
Perfect submission, all is at rest,
I in my Saviour am happy and blest;
Watching and waiting, looking above,
Filled with His goodness, lost in His love.
''';

  static const _holyHolyHoly = '''
[Verse 1]
Holy, holy, holy! Lord God Almighty!
Early in the morning our song shall rise to Thee;
Holy, holy, holy! Merciful and mighty!
God in three Persons, blessed Trinity!

[Verse 2]
Holy, holy, holy! All the saints adore Thee,
Casting down their golden crowns around the glassy sea;
Cherubim and seraphim falling down before Thee,
Which wert, and art, and evermore shalt be.

[Verse 3]
Holy, holy, holy! Though the darkness hide Thee,
Though the eye of sinful man Thy glory may not see;
Only Thou art holy; there is none beside Thee,
Perfect in power, in love, and purity.

[Verse 4]
Holy, holy, holy! Lord God Almighty!
All Thy works shall praise Thy name, in earth, and sky, and sea;
Holy, holy, holy! Merciful and mighty!
God in three Persons, blessed Trinity!
''';

  static const _itIsWell = '''
[Verse 1]
When peace like a river attendeth my way,
When sorrows like sea billows roll;
Whatever my lot, Thou hast taught me to say,
It is well, it is well with my soul.

[Chorus]
It is well with my soul,
It is well, it is well with my soul.

[Verse 2]
Though Satan should buffet, though trials should come,
Let this blest assurance control,
That Christ hath regarded my helpless estate,
And hath shed His own blood for my soul.

[Verse 3]
My sin, oh, the bliss of this glorious thought!
My sin, not in part but the whole,
Is nailed to the cross, and I bear it no more,
Praise the Lord, praise the Lord, O my soul!

[Verse 4]
And Lord, haste the day when my faith shall be sight,
The clouds be rolled back as a scroll;
The trump shall resound, and the Lord shall descend,
Even so, it is well with my soul.
''';

  static const _rockOfAges = '''
[Verse 1]
Rock of Ages, cleft for me,
Let me hide myself in Thee;
Let the water and the blood,
From Thy wounded side which flowed,
Be of sin the double cure,
Save from wrath and make me pure.

[Verse 2]
Not the labours of my hands
Can fulfil Thy law's demands;
Could my zeal no respite know,
Could my tears for ever flow,
All for sin could not atone;
Thou must save, and Thou alone.

[Verse 3]
Nothing in my hand I bring,
Simply to Thy cross I cling;
Naked, come to Thee for dress;
Helpless, look to Thee for grace;
Foul, I to the fountain fly;
Wash me, Saviour, or I die.

[Verse 4]
While I draw this fleeting breath,
When mine eyes shall close in death,
When I soar to worlds unknown,
See Thee on Thy judgment throne,
Rock of Ages, cleft for me,
Let me hide myself in Thee.
''';

  static const _whatAFriend = '''
[Verse 1]
What a Friend we have in Jesus,
All our sins and griefs to bear!
What a privilege to carry
Everything to God in prayer!
O what peace we often forfeit,
O what needless pain we bear,
All because we do not carry
Everything to God in prayer!

[Verse 2]
Have we trials and temptations?
Is there trouble anywhere?
We should never be discouraged;
Take it to the Lord in prayer.
Can we find a friend so faithful
Who will all our sorrows share?
Jesus knows our every weakness;
Take it to the Lord in prayer.

[Verse 3]
Are we weak and heavy laden,
Cumbered with a load of care?
Precious Saviour, still our refuge;
Take it to the Lord in prayer.
Do thy friends despise, forsake thee?
Take it to the Lord in prayer!
In His arms He'll take and shield thee;
Thou wilt find a solace there.
''';
}
