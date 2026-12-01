import { icon, Layer, marker, Marker, MarkerClusterGroup, MarkerClusterGroupOptions, tileLayer, TileLayer, TileLayerOptions } from "leaflet";
// The plugin adds markerClusterGroup to Leaflet's global object (window.L). The bundler gives
// this module its own copy of Leaflet's exports, without the plugin's additions, so take it
// from window.L, as @bluehalo/ngx-leaflet-markercluster does.
import "leaflet.markercluster";
const markerClusterGroup = (options?: MarkerClusterGroupOptions): MarkerClusterGroup =>
  (window as unknown as { L: { markerClusterGroup: (o?: MarkerClusterGroupOptions) => MarkerClusterGroup } }).L.markerClusterGroup(options);
import { PoiRecord } from "../models/custom-types";

export const createTileLayer = (
    tileId: string,
    tileUrl: string,
    attribution: string,
    token: string
): TileLayer => {
    // accessToken fills {accessToken} in tile URLs that need one (Leaflet's types no longer
    // allow extra options, hence the wider type)
    const options: TileLayerOptions & { accessToken: string } = {
      id: tileId,
      attribution: attribution,
      tileSize: 512,
      maxZoom: 18,
      zoomOffset: -1,
      accessToken: token
    };
    return tileLayer(tileUrl, options);
}

export const createDefaultMarker = (
  info: string,
  lat: number,
  lng: number
): Marker => {
  return marker([lat, lng], {
    icon: icon({
      iconSize: [25, 41],
      iconAnchor: [13, 41],
      iconUrl: 'leaflet/marker-icon.png',
      iconRetinaUrl: 'leaflet/marker-icon-2x.png',
      shadowUrl: 'leaflet/marker-shadow.png'
    })
  }
  ).bindPopup(info);
}

export const createNewBackendLayer = (
  dataPoints:PoiRecord[]
  ): Layer =>  {
  const newLayer = markerClusterGroup();
  dataPoints.map(poi => {
    var info = '<p><strong>'+poi.name+'</strong>';
    info += (poi.description ? '<br/><i>'+poi.description+'</i>' : '');
    info += '</p><p>lat: '+poi.coordinates[0]+'<br/>lon: '+poi.coordinates[1]+'</p>';
    createDefaultMarker(info,poi.coordinates[0],poi.coordinates[1])
      .addTo(newLayer)
    }
  );
  return newLayer;
}
