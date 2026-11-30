import QtQuick 2.1
import qb.components 1.0

/*
 * Tile for showing boiler burner minutes of today 
 * usefull for Spanish users without gas meter.
 * The Toon logs burner minutes once an hour, so the value can be up to an hour behind.
 *
 */

Tile {
    id: boilerBurnerMinutesTile
    

	Text {
	    id: burnerLabel
	    
	    text: qsTr("Boiler burning today:")
	    anchors {
		top: parent.top
		left: parent.left
		leftMargin: isNxt ? 13 : 10
		topMargin: isNxt ? 13 : 10
	    }
	    font {
		family: qfont.bold.name
		pixelSize: isNxt ? 24 : 18
	    }
	    color: (typeof dimmableColors !== 'undefined') ? dimmableColors.clockTileColor : colors.clockTileColor
	}

	Text { 
	    id: burnerMinutes
	    
	    text: app.formatValue( app.boilerBurnerMinutesToday, 0 ) + " " + qsTr("min")
	    anchors {
		top: burnerLabel.bottom
		topMargin: isNxt ? 12 : 15
		left: burnerLabel.left
		leftMargin: isNxt ? 75 : 60
	    }
	    font {
		family: qfont.bold.name
		pixelSize: isNxt ? 24 : 18
	    }
	    color: (typeof dimmableColors !== 'undefined') ? dimmableColors.clockTileColor : colors.clockTileColor
	}
}
